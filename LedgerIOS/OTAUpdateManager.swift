import CryptoKit
import Foundation

struct OTAManifest: Codable {
    struct FileEntry: Codable {
        let path: String
        let sha256: String
        let size: Int?
    }

    let version: String
    let minAppVersion: String?
    let notes: String?
    let baseUrl: String
    let releaseUrl: String?
    let files: [FileEntry]
}

struct OTAState: Codable {
    var activeVersion: String?
    var previousVersion: String?
    var pendingVerificationVersion: String?
    var blacklistedVersions: [String] = []
    var lastCheckedAt: Date?
}

struct BundledWebVersion: Codable {
    let version: String
    let minAppVersion: String?
    let notes: String?
}

enum OTAEvent {
    case checking
    case upToDate(version: String)
    case updateReady(version: String, notes: String?)
    case nativeUpdateRequired(minAppVersion: String, releaseUrl: String?)
    case rolledBack(failedVersion: String, activeVersion: String)
    case failed(message: String)
}

final class LedgerStorageStore {
    static let shared = LedgerStorageStore()

    private let queue = DispatchQueue(label: "com.ledger.personal.storage", qos: .userInitiated)
    private let fileURL: URL
    private let backupURL: URL

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("LedgerData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("ledger-data.json")
        self.backupURL = dir.appendingPathComponent("ledger-data.bak.json")
    }

    func loadJSON() -> String? {
        queue.sync {
            if let data = try? Data(contentsOf: fileURL),
               let text = String(data: data, encoding: .utf8),
               isValidJSON(data) {
                return text
            }
            if let data = try? Data(contentsOf: backupURL),
               let text = String(data: data, encoding: .utf8),
               isValidJSON(data) {
                return text
            }
            return nil
        }
    }

    func saveJSON(_ json: String) {
        guard let data = json.data(using: .utf8), isValidJSON(data) else { return }
        queue.async { [fileURL, backupURL] in
            if FileManager.default.fileExists(atPath: fileURL.path) {
                if let existing = try? Data(contentsOf: fileURL), self.isValidJSON(existing) {
                    try? existing.write(to: backupURL, options: .atomic)
                }
            }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func isValidJSON(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }
}

@MainActor
final class OTAUpdateManager {
    static let shared = OTAUpdateManager()

    static let manifestURLs: [URL] = [
        URL(string: "https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/manifest.json")!,
        URL(string: "https://minosssh1.github.io/Ledger-ios/manifest.json")!
    ]
    static let defaultReleaseURL = "https://github.com/minosssh1/Ledger-ios/releases/latest"
    static let requiredFiles = ["index.html", "style.css", "app.js"]

    private let fileManager = FileManager.default
    private let rootDir: URL
    private let versionsDir: URL
    private let stagingDir: URL
    private let stateURL: URL
    private let session: URLSession

    private(set) var state: OTAState
    private(set) var stagedReadyVersion: String?
    private(set) var stagedReadyNotes: String?
    private var isChecking = false
    private var watchdogTask: Task<Void, Never>?

    var onEvent: ((OTAEvent) -> Void)?
    var onReloadRequired: (() -> Void)?

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.1"
    }

    lazy var bundledWebVersion: String = {
        if let url = bundledResourceURL(for: "web-version.json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(BundledWebVersion.self, from: data),
           !decoded.version.isEmpty {
            return decoded.version
        }
        return appVersion
    }()

    var effectiveWebVersion: String {
        state.activeVersion ?? bundledWebVersion
    }

    var isRunningOTA: Bool {
        state.activeVersion != nil
    }

    var needsBootVerification: Bool {
        guard let active = state.activeVersion else { return false }
        return state.pendingVerificationVersion == active
    }

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.rootDir = appSupport.appendingPathComponent("LedgerOTA", isDirectory: true)
        self.versionsDir = rootDir.appendingPathComponent("versions", isDirectory: true)
        self.stagingDir = rootDir.appendingPathComponent("staging", isDirectory: true)
        self.stateURL = rootDir.appendingPathComponent("state.json")

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)

        try? fileManager.createDirectory(at: versionsDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: stateURL),
           let loaded = try? JSONDecoder().decode(OTAState.self, from: data) {
            self.state = loaded
        } else {
            self.state = OTAState()
        }

        recoverFromInterruptedBootIfNeeded()
        validateActiveVersionIntegrity()
    }

    private func recoverFromInterruptedBootIfNeeded() {
        // If the app crashed before the previous OTA boot confirmed readiness, roll back immediately.
        if let pending = state.pendingVerificationVersion {
            if !state.blacklistedVersions.contains(pending) {
                state.blacklistedVersions.append(pending)
            }
            if state.activeVersion == pending {
                state.activeVersion = state.previousVersion
                state.previousVersion = nil
            }
            state.pendingVerificationVersion = nil
            saveState()
        }
    }

    private func validateActiveVersionIntegrity() {
        guard let active = state.activeVersion else { return }
        if compareSemVer(bundledWebVersion, active) == .orderedDescending {
            // Native app was updated with a newer bundled web version than the old OTA.
            state.activeVersion = nil
            state.previousVersion = nil
            state.pendingVerificationVersion = nil
            saveState()
            return
        }
        let dir = versionsDir.appendingPathComponent(active, isDirectory: true)
        let allPresent = Self.requiredFiles.allSatisfy { file in
            let path = dir.appendingPathComponent(file).path
            return fileManager.fileExists(atPath: path)
        }
        if !allPresent {
            state.activeVersion = nil
            state.pendingVerificationVersion = nil
            saveState()
        }
    }

    func activeWebDirectoryURL() -> URL? {
        if let active = state.activeVersion {
            let dir = versionsDir.appendingPathComponent(active, isDirectory: true)
            if fileManager.fileExists(atPath: dir.appendingPathComponent("index.html").path) {
                return dir
            }
        }
        return bundledWebDirectoryURL()
    }

    func bundledWebDirectoryURL() -> URL? {
        bundledResourceURL(for: "index.html")?.deletingLastPathComponent()
    }

    func bundledResourceURL(for filename: String) -> URL? {
        let name = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        let bundle = Bundle.main
        return bundle.url(forResource: name, withExtension: ext, subdirectory: "WebApp")
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "Resources")
            ?? bundle.url(forResource: name, withExtension: ext)
    }

    func resolveFileURL(relativePath: String) -> URL? {
        let clean = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !clean.isEmpty, !clean.contains(".."), !clean.contains("\\") else {
            return nil
        }

        if let active = state.activeVersion {
            let otaFile = versionsDir
                .appendingPathComponent(active, isDirectory: true)
                .appendingPathComponent(clean)
            if fileManager.fileExists(atPath: otaFile.path) {
                return otaFile
            }
        }

        if let bundleDir = bundledWebDirectoryURL() {
            let bundleFile = bundleDir.appendingPathComponent(clean)
            if fileManager.fileExists(atPath: bundleFile.path) {
                return bundleFile
            }
        }
        return nil
    }

    func startBootWatchdogIfNeeded() {
        watchdogTask?.cancel()
        guard needsBootVerification else { return }
        watchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.rollbackPendingVersion(reason: "Таймаут загрузки обновления")
        }
    }

    func markBootSucceeded() {
        watchdogTask?.cancel()
        watchdogTask = nil
        if state.pendingVerificationVersion != nil {
            state.pendingVerificationVersion = nil
            saveState()
            cleanupOldVersions()
        }
    }

    func rollbackPendingVersion(reason: String) {
        watchdogTask?.cancel()
        watchdogTask = nil
        guard let failed = state.pendingVerificationVersion ?? state.activeVersion else { return }
        if !state.blacklistedVersions.contains(failed) {
            state.blacklistedVersions.append(failed)
        }
        let fallback = state.previousVersion
        state.activeVersion = (fallback != nil && fallback != failed) ? fallback : nil
        state.previousVersion = nil
        state.pendingVerificationVersion = nil
        saveState()
        onEvent?(.rolledBack(failedVersion: failed, activeVersion: effectiveWebVersion))
        onReloadRequired?()
    }

    func applyStagedUpdate() {
        guard let version = stagedReadyVersion else { return }
        let targetDir = versionsDir.appendingPathComponent(version, isDirectory: true)
        let allPresent = Self.requiredFiles.allSatisfy {
            fileManager.fileExists(atPath: targetDir.appendingPathComponent($0).path)
        }
        guard allPresent else {
            stagedReadyVersion = nil
            stagedReadyNotes = nil
            onEvent?(.failed(message: "Файлы обновления повреждены"))
            return
        }

        state.previousVersion = state.activeVersion
        state.activeVersion = version
        state.pendingVerificationVersion = version
        saveState()

        stagedReadyVersion = nil
        stagedReadyNotes = nil
        onReloadRequired?()
    }

    func checkForUpdates(manual: Bool = false) {
        if isChecking { return }
        if !manual, let last = state.lastCheckedAt, Date().timeIntervalSince(last) < 900 {
            return
        }
        isChecking = true
        if manual {
            onEvent?(.checking)
        }

        Task { [weak self] in
            guard let self else { return }
            defer { self.isChecking = false }
            await self.performCheck(manual: manual)
        }
    }

    private func performCheck(manual: Bool) async {
        do {
            let manifest = try await fetchManifest()
            state.lastCheckedAt = Date()
            saveState()

            // Check native binary compatibility first.
            if let minApp = manifest.minAppVersion,
               compareSemVer(appVersion, minApp) == .orderedAscending {
                onEvent?(.nativeUpdateRequired(
                    minAppVersion: minApp,
                    releaseUrl: manifest.releaseUrl ?? Self.defaultReleaseURL
                ))
                return
            }

            // Skip if blacklisted or not newer than current effective version.
            if state.blacklistedVersions.contains(manifest.version) {
                if manual {
                    onEvent?(.upToDate(version: effectiveWebVersion))
                }
                return
            }

            if compareSemVer(manifest.version, effectiveWebVersion) != .orderedDescending {
                if manual {
                    onEvent?(.upToDate(version: effectiveWebVersion))
                }
                return
            }

            // If already downloaded and staged, just notify UI.
            if stagedReadyVersion == manifest.version {
                onEvent?(.updateReady(version: manifest.version, notes: manifest.notes))
                return
            }

            // Validate manifest files list.
            let manifestPaths = Set(manifest.files.map(\.path))
            for required in Self.requiredFiles where !manifestPaths.contains(required) {
                if manual {
                    onEvent?(.failed(message: "Неполный манифест обновления"))
                }
                return
            }

            // Download and verify into staging directory.
            try await downloadAndVerify(manifest: manifest)

            stagedReadyVersion = manifest.version
            stagedReadyNotes = manifest.notes
            onEvent?(.updateReady(version: manifest.version, notes: manifest.notes))
        } catch {
            if manual {
                onEvent?(.failed(message: "Нет сети или ошибка проверки обновлений"))
            }
        }
    }

    private func fetchManifest() async throws -> OTAManifest {
        var lastError: Error = NSError(domain: "OTA", code: 1000, userInfo: [NSLocalizedDescriptionKey: "Сервер обновлений недоступен"])
        let timestamp = String(Int(Date().timeIntervalSince1970))

        for baseURL in Self.manifestURLs {
            var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
            components?.queryItems = [URLQueryItem(name: "t", value: timestamp)]
            guard let url = components?.url else { continue }

            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 12)
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    continue
                }
                return try JSONDecoder().decode(OTAManifest.self, from: data)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func downloadAndVerify(manifest: OTAManifest) async throws {
        let safeVersion = manifest.version.replacingOccurrences(of: "/", with: "_")
        let versionStaging = stagingDir.appendingPathComponent(safeVersion, isDirectory: true)
        let versionFinal = versionsDir.appendingPathComponent(safeVersion, isDirectory: true)

        if fileManager.fileExists(atPath: versionStaging.path) {
            try fileManager.removeItem(at: versionStaging)
        }
        try fileManager.createDirectory(at: versionStaging, withIntermediateDirectories: true)

        let baseTrimmed = manifest.baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        for entry in manifest.files {
            guard !entry.path.isEmpty,
                  !entry.path.contains(".."),
                  !entry.path.hasPrefix("/") else {
                throw NSError(domain: "OTA", code: 1001, userInfo: [NSLocalizedDescriptionKey: "Небезопасный путь файла"])
            }

            guard let fileURL = URL(string: "\(baseTrimmed)/\(entry.path)?v=\(safeVersion)") else {
                throw NSError(domain: "OTA", code: 1002, userInfo: [NSLocalizedDescriptionKey: "Некорректный URL файла"])
            }

            let request = URLRequest(url: fileURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
                throw NSError(domain: "OTA", code: 1003, userInfo: [NSLocalizedDescriptionKey: "Ошибка скачивания \(entry.path)"])
            }

            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == entry.sha256.lowercased() else {
                throw NSError(domain: "OTA", code: 1004, userInfo: [NSLocalizedDescriptionKey: "Не совпал SHA-256 для \(entry.path)"])
            }

            let destFile = versionStaging.appendingPathComponent(entry.path)
            try fileManager.createDirectory(at: destFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destFile, options: .atomic)
        }

        if fileManager.fileExists(atPath: versionFinal.path) {
            try fileManager.removeItem(at: versionFinal)
        }
        try fileManager.moveItem(at: versionStaging, to: versionFinal)
    }

    private func cleanupOldVersions() {
        let keep = Set([state.activeVersion, state.previousVersion, stagedReadyVersion].compactMap { $0 })
        guard let entries = try? fileManager.contentsOfDirectory(at: versionsDir, includingPropertiesForKeys: nil) else {
            return
        }
        for entry in entries where !keep.contains(entry.lastPathComponent) {
            try? fileManager.removeItem(at: entry)
        }
    }

    private func saveState() {
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    private func compareSemVer(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func parts(_ s: String) -> [Int] {
            let core = s.split(separator: "-", maxSplits: 1).first.map(String.init) ?? s
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(lhs)
        let b = parts(rhs)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av < bv { return .orderedAscending }
            if av > bv { return .orderedDescending }
        }
        return .orderedSame
    }
}
