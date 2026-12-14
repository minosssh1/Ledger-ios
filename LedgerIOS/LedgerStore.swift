import Foundation
import SwiftUI
import UIKit

@MainActor
final class LedgerStore: ObservableObject {
    @Published private(set) var transactions: [TransactionItem] = []
    @Published private(set) var subscriptions: [SubscriptionItem] = []
    @Published private(set) var goals: [GoalItem] = []
    @Published private(set) var baseBalance: Double = 0
    @Published var hideBalance: Bool = false

    @Published var toastMessage: String?
    @Published var availableUpdate: NativeReleaseInfo?
    @Published var isCheckingUpdates: Bool = false

    private let fileURL: URL
    private let backupURL: URL
    private let ioQueue = DispatchQueue(label: "com.ledger.personal.store", qos: .userInitiated)
    private var toastTask: Task<Void, Never>?
    private var lastUpdateCheck: Date?

    private static let manifestURL = URL(string: "https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/manifest.json")!
    private static let appsFeedURL = URL(string: "https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/apps.json")!
    private static let defaultInstallPlistURL = "https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/install.plist"
    private static let defaultReleaseURL = "https://github.com/minosssh1/Ledger-ios/releases/latest"

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0"
    }

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("LedgerData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("ledger-data.json")
        self.backupURL = dir.appendingPathComponent("ledger-data.bak.json")
        load()
    }

    // MARK: - Computed Metrics

    var totalIncome: Double {
        transactions.filter { $0.type == .income }.reduce(0) { $0 + $1.amount }
    }

    var totalExpense: Double {
        transactions.filter { $0.type == .expense }.reduce(0) { $0 + $1.amount }
    }

    var currentBalance: Double {
        baseBalance + totalIncome - totalExpense
    }

    var activeSubscriptions: [SubscriptionItem] {
        subscriptions.filter { $0.active }
    }

    var monthlySubscriptionLoad: Double {
        activeSubscriptions.reduce(0) { partial, sub in
            partial + sub.amount * (sub.period == .yearly ? 1.0 / 12.0 : 1.0)
        }
    }

    var yearlySubscriptionLoad: Double {
        monthlySubscriptionLoad * 12.0
    }

    var sortedTransactions: [TransactionItem] {
        transactions.sorted { $0.date > $1.date }
    }

    func weeklyBars(for mode: TxType) -> [DayBarData] {
        let calendar = Calendar.current
        let today = Date()
        return (0..<7).map { offset in
            let daysAgo = 6 - offset
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            let iso = LedgerFormat.iso(from: date)
            let sum = transactions
                .filter { $0.type == mode && $0.date == iso }
                .reduce(0) { $0 + $1.amount }
            return DayBarData(
                id: offset,
                isoDate: iso,
                shortLabel: LedgerFormat.shortWeekday(for: date),
                amount: sum
            )
        }
    }

    func categoryTotals(for mode: TxType) -> [CategoryTotal] {
        let defaults = mode == .income ? LedgerFormat.incomeCategories : LedgerFormat.expenseCategories
        var buckets: [String: Double] = [:]
        for tx in transactions where tx.type == mode {
            let cat = tx.category.isEmpty ? "Другое" : tx.category
            buckets[cat, default: 0] += tx.amount
        }

        var merged = buckets
            .map { CategoryTotal(id: $0.key, name: $0.key, amount: $0.value) }
            .sorted { $0.amount > $1.amount }

        for name in defaults {
            if merged.count >= 6 { break }
            if !merged.contains(where: { $0.name == name }) {
                merged.append(CategoryTotal(id: name, name: name, amount: 0))
            }
        }
        return Array(merged.prefix(6))
    }

    // MARK: - Persistence

    private func load() {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: fileURL),
           let snapshot = try? decoder.decode(LedgerDataSnapshot.self, from: data) {
            applySnapshot(snapshot)
            return
        }
        if let data = try? Data(contentsOf: backupURL),
           let snapshot = try? decoder.decode(LedgerDataSnapshot.self, from: data) {
            applySnapshot(snapshot)
            return
        }
    }

    private func applySnapshot(_ snapshot: LedgerDataSnapshot) {
        transactions = snapshot.transactions
        subscriptions = snapshot.subscriptions
        goals = snapshot.goals
        baseBalance = snapshot.baseBalance
        hideBalance = snapshot.hideBalance
    }

    private func save() {
        let snapshot = LedgerDataSnapshot(
            transactions: transactions,
            subscriptions: subscriptions,
            goals: goals,
            baseBalance: baseBalance,
            hideBalance: hideBalance
        )
        guard let encoded = try? JSONEncoder().encode(snapshot) else { return }
        let fileURL = self.fileURL
        let backupURL = self.backupURL
        ioQueue.async {
            if FileManager.default.fileExists(atPath: fileURL.path),
               let previous = try? Data(contentsOf: fileURL),
               !previous.isEmpty {
                try? previous.write(to: backupURL, options: .atomic)
            }
            try? encoded.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - Mutations

    func setCurrentBalance(_ target: Double) {
        baseBalance = target - (totalIncome - totalExpense)
        save()
        haptic(.medium)
        showToast("Баланс обновлён: \(LedgerFormat.money(currentBalance))")
    }

    func adjustCurrentBalance(by delta: Double) {
        baseBalance += delta
        save()
        haptic(.light)
        showToast("Баланс: \(LedgerFormat.money(currentBalance))")
    }

    func togglePrivacy() {
        hideBalance.toggle()
        save()
        haptic(.light)
    }

    func addTransaction(type: TxType, title: String, amount: Double, category: String, date: Date) {
        let item = TransactionItem(
            type: type,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount,
            category: category.isEmpty ? "Другое" : category,
            date: LedgerFormat.iso(from: date)
        )
        transactions.insert(item, at: 0)
        save()
        haptic(.medium)
        showToast("Операция добавлена")
    }

    func deleteTransaction(_ id: String) {
        transactions.removeAll { $0.id == id }
        save()
        haptic(.light)
        showToast("Операция удалена")
    }

    func addSubscription(name: String, amount: Double, period: SubPeriod, nextDate: Date, symbol: String? = nil) {
        let item = SubscriptionItem(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount,
            period: period,
            nextDate: LedgerFormat.iso(from: nextDate),
            active: true,
            symbol: symbol
        )
        subscriptions.insert(item, at: 0)
        save()
        haptic(.medium)
        showToast("Подписка добавлена")
    }

    func toggleSubscriptionActive(_ id: String) {
        guard let idx = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        subscriptions[idx].active.toggle()
        save()
        haptic(.light)
        showToast(subscriptions[idx].active ? "Подписка активна" : "Подписка на паузе")
    }

    func deleteSubscription(_ id: String) {
        subscriptions.removeAll { $0.id == id }
        save()
        haptic(.light)
        showToast("Подписка удалена")
    }

    func addGoal(name: String, target: Double, saved: Double, note: String) {
        let item = GoalItem(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            target: max(1, target),
            saved: max(0, saved),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        goals.insert(item, at: 0)
        save()
        haptic(.medium)
        showToast("Цель создана")
    }

    func contributeGoal(_ id: String, amount: Double) {
        guard amount > 0, let idx = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[idx].saved += amount
        save()
        haptic(.medium)
        showToast("Цель пополнена")
    }

    func deleteGoal(_ id: String) {
        goals.removeAll { $0.id == id }
        save()
        haptic(.light)
        showToast("Цель удалена")
    }

    // MARK: - Native Release Update Checker

    func checkForUpdates(manual: Bool) {
        if isCheckingUpdates { return }
        if !manual, let last = lastUpdateCheck, Date().timeIntervalSince(last) < 1800 {
            return
        }
        isCheckingUpdates = true
        if manual {
            showToast("Проверяю обновления...")
        }

        Task {
            defer { self.isCheckingUpdates = false }
            do {
                if let info = try await fetchFromManifest() {
                    self.lastUpdateCheck = Date()
                    if Self.compareSemVer(info.version, self.appVersion) == .orderedDescending {
                        self.availableUpdate = info
                    } else {
                        self.availableUpdate = nil
                        if manual { self.showToast("Установлена последняя версия v\(self.appVersion)") }
                    }
                    return
                }

                // Fallback to apps.json if manifest.json is temporarily unavailable
                var components = URLComponents(url: Self.appsFeedURL, resolvingAgainstBaseURL: false)
                components?.queryItems = [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
                guard let url = components?.url else { return }

                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
                request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    if manual { self.showToast("Сервер обновлений недоступен") }
                    return
                }

                let decoded = try JSONDecoder().decode(AppsFeedResponse.self, from: data)
                self.lastUpdateCheck = Date()

                guard let latest = decoded.apps.first?.versions.first else {
                    if manual { self.showToast("Версия v\(self.appVersion) актуальна") }
                    return
                }

                if Self.compareSemVer(latest.version, self.appVersion) == .orderedDescending {
                    self.availableUpdate = NativeReleaseInfo(
                        version: latest.version,
                        notes: latest.localizedDescription ?? "Доступна новая сборка Ledger iOS",
                        itmsURL: Self.makeItmsURL(plistURL: Self.defaultInstallPlistURL, version: latest.version),
                        downloadURL: latest.downloadURL ?? Self.defaultReleaseURL,
                        releasePageURL: Self.defaultReleaseURL
                    )
                } else {
                    self.availableUpdate = nil
                    if manual {
                        self.showToast("Установлена последняя версия v\(self.appVersion)")
                    }
                }
            } catch {
                if manual {
                    self.showToast("Не удалось проверить обновления")
                }
            }
        }
    }

    private func fetchFromManifest() async throws -> NativeReleaseInfo? {
        var components = URLComponents(url: Self.manifestURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }

        let manifest = try JSONDecoder().decode(OTAManifestResponse.self, from: data)
        let plistBase = manifest.installPlistUrl ?? Self.defaultInstallPlistURL
        let itms = Self.makeItmsURL(plistURL: plistBase, version: manifest.version) ?? manifest.itmsInstallUrl
        return NativeReleaseInfo(
            version: manifest.version,
            notes: manifest.notes ?? "Доступна новая сборка Ledger iOS",
            itmsURL: itms,
            downloadURL: manifest.signedIpaUrl ?? manifest.unsignedIpaUrl ?? manifest.releaseUrl ?? Self.defaultReleaseURL,
            releasePageURL: manifest.releaseUrl ?? Self.defaultReleaseURL
        )
    }

    private static func makeItmsURL(plistURL: String, version: String) -> String? {
        let separator = plistURL.contains("?") ? "&" : "?"
        let cacheBusted = "\(plistURL)\(separator)v=\(version)"
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = cacheBusted.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return "itms-services://?action=download-manifest&url=\(encoded)"
    }

    // MARK: - Helpers

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.toastMessage = nil
            }
        }
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private static func compareSemVer(_ lhs: String, _ rhs: String) -> ComparisonResult {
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

private struct OTAManifestResponse: Decodable {
    let version: String
    let notes: String?
    let installPlistUrl: String?
    let itmsInstallUrl: String?
    let signedIpaUrl: String?
    let unsignedIpaUrl: String?
    let releaseUrl: String?
}

private struct AppsFeedResponse: Decodable {
    struct AppEntry: Decodable {
        struct VersionEntry: Decodable {
            let version: String
            let localizedDescription: String?
            let downloadURL: String?
        }
        let versions: [VersionEntry]
    }
    let apps: [AppEntry]
}
