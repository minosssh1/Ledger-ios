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

    @Published private(set) var nickname: String = ""
    @Published private(set) var avatarBase64: String?
    @Published private(set) var avatarSymbol: String?
    @Published private(set) var avatarImage: UIImage?
    @Published var autoSyncOnLaunch: Bool {
        didSet {
            UserDefaults.standard.set(autoSyncOnLaunch, forKey: Self.autoSyncDefaultsKey)
        }
    }

    @Published var session: SupabaseSession?
    @Published var syncState: SyncState = .localOnly
    @Published var authBusy: Bool = false
    @Published var authError: String?
    @Published var authNotice: String?

    @Published var toastMessage: String?
    @Published var availableUpdate: NativeReleaseInfo?
    @Published var isCheckingUpdates: Bool = false

    private let authService = SupabaseAuthService()
    private let fileURL: URL
    private let backupURL: URL
    private let ioQueue = DispatchQueue(label: "com.ledger.personal.store", qos: .userInitiated)
    private var localUpdatedAt: Date = Date(timeIntervalSince1970: 0)
    private var toastTask: Task<Void, Never>?
    private var cloudDebounceTask: Task<Void, Never>?
    private var lastUpdateCheck: Date?
    private var lastAutoSyncAt: Date?
    private var hasCompletedInitialSync = false
    private var isSyncingCloud = false
    private var hasPendingCloudUpload: Bool {
        didSet {
            UserDefaults.standard.set(hasPendingCloudUpload, forKey: Self.pendingUploadDefaultsKey)
        }
    }

    private static let autoSyncDefaultsKey = "com.ledger.personal.autoSyncOnLaunch"
    private static let pendingUploadDefaultsKey = "com.ledger.personal.pendingCloudUpload"
    private static let manifestURL = URL(string: "https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/manifest.json")!
    private static let appsFeedURL = URL(string: "https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/apps.json")!
    private static let defaultInstallPlistURL = "https://ckpfmihffwhwwtuciikh.supabase.co/functions/v1/ota-install/install.plist"
    private static let defaultReleaseURL = "https://github.com/minosssh1/Ledger-ios/releases/latest"

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.2.0"
    }

    init() {
        if UserDefaults.standard.object(forKey: Self.autoSyncDefaultsKey) == nil {
            self.autoSyncOnLaunch = true
            UserDefaults.standard.set(true, forKey: Self.autoSyncDefaultsKey)
        } else {
            self.autoSyncOnLaunch = UserDefaults.standard.bool(forKey: Self.autoSyncDefaultsKey)
        }
        self.hasPendingCloudUpload = UserDefaults.standard.bool(forKey: Self.pendingUploadDefaultsKey)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("LedgerData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("ledger-data.json")
        self.backupURL = dir.appendingPathComponent("ledger-data.bak.json")

        load()
        self.session = authService.loadSavedSession()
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

    var displayName: String {
        let cleanNick = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanNick.isEmpty { return cleanNick }
        if let label = session?.user.bestLabel, !label.isEmpty { return label }
        return "Привязать аккаунт"
    }

    var displayInitial: String {
        let cleanNick = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ch = cleanNick.first {
            return String(ch).uppercased()
        }
        return session?.user.avatarInitial ?? "Я"
    }

    var fallbackAvatarURL: URL? {
        guard avatarImage == nil, avatarSymbol == nil,
              let urlStr = session?.user.avatarURL, !urlStr.isEmpty else {
            return nil
        }
        return URL(string: urlStr)
    }

    private var hasAnyLocalData: Bool {
        let hasNick = !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return !transactions.isEmpty
            || !subscriptions.isEmpty
            || !goals.isEmpty
            || abs(baseBalance) > 0.001
            || hasNick
            || avatarBase64 != nil
            || avatarSymbol != nil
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

    // MARK: - Local Persistence

    private func currentSnapshot() -> LedgerDataSnapshot {
        LedgerDataSnapshot(
            transactions: transactions,
            subscriptions: subscriptions,
            goals: goals,
            baseBalance: baseBalance,
            hideBalance: hideBalance,
            nickname: nickname,
            avatarBase64: avatarBase64,
            avatarSymbol: avatarSymbol,
            updatedAt: localUpdatedAt
        )
    }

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
        nickname = snapshot.nickname
        avatarBase64 = snapshot.avatarBase64
        avatarSymbol = snapshot.avatarSymbol
        avatarImage = Self.decodeImage(fromBase64: snapshot.avatarBase64)
        localUpdatedAt = snapshot.updatedAt
    }

    private func saveLocal(markDirty: Bool, triggerCloudSync: Bool) {
        if markDirty {
            localUpdatedAt = Date()
            if session != nil {
                hasPendingCloudUpload = true
            }
        }
        let snapshot = currentSnapshot()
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
        if triggerCloudSync && session != nil {
            scheduleCloudUpload()
        }
    }

    // MARK: - Auth & Cloud Sync

    func signInWithOAuth(provider: OAuthProvider) async {
        authError = nil
        authNotice = nil
        authBusy = true
        defer { authBusy = false }

        do {
            let newSession = try await authService.signInWithOAuth(provider: provider)
            self.session = newSession
            haptic(.medium)
            await syncWithCloud(manual: true, mergeOnConflict: true)
            showToast("Вход выполнен: \(newSession.user.bestLabel)")
        } catch SupabaseServiceError.cancelled {
            // Silent cancel
        } catch {
            authError = error.localizedDescription
        }
    }

    func signInWithEmail(email: String, password: String) async {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanEmail.isEmpty, password.count >= 6 else {
            authError = "Введи почту и пароль (минимум 6 символов)"
            return
        }
        authError = nil
        authNotice = nil
        authBusy = true
        defer { authBusy = false }

        do {
            let newSession = try await authService.signInWithEmail(email: cleanEmail, password: password)
            self.session = newSession
            haptic(.medium)
            await syncWithCloud(manual: true, mergeOnConflict: true)
            showToast("Вход выполнен")
        } catch {
            authError = error.localizedDescription
        }
    }

    func signUpWithEmail(email: String, password: String) async {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanEmail.isEmpty, password.count >= 6 else {
            authError = "Введи почту и пароль (минимум 6 символов)"
            return
        }
        authError = nil
        authNotice = nil
        authBusy = true
        defer { authBusy = false }

        do {
            let outcome = try await authService.signUpWithEmail(email: cleanEmail, password: password)
            switch outcome {
            case .signedIn(let newSession):
                self.session = newSession
                haptic(.medium)
                await syncWithCloud(manual: true, mergeOnConflict: true)
                showToast("Аккаунт создан и привязан")
            case .confirmationRequired(let targetEmail):
                haptic(.light)
                authNotice = "Письмо отправлено на \(targetEmail). Подтверди почту и нажми «Войти»."
            }
        } catch {
            authError = error.localizedDescription
        }
    }

    func signOut() async {
        cloudDebounceTask?.cancel()
        cloudDebounceTask = nil
        hasPendingCloudUpload = false
        hasCompletedInitialSync = false
        let current = session
        session = nil
        syncState = .localOnly
        authError = nil
        authNotice = nil
        await authService.signOut(session: current)
        haptic(.light)
        showToast("Вышел из аккаунта (данные остались на устройстве)")
    }

    func handleAppDidBecomeActive() {
        checkForUpdates(manual: false)
        guard session != nil, autoSyncOnLaunch else { return }
        if let last = lastAutoSyncAt, Date().timeIntervalSince(last) < 3.0 {
            return
        }
        lastAutoSyncAt = Date()
        let shouldMerge = !hasCompletedInitialSync || hasPendingCloudUpload
        Task { [weak self] in
            guard let self else { return }
            await self.syncWithCloud(manual: false, mergeOnConflict: shouldMerge)
            self.hasCompletedInitialSync = true
        }
    }

    func handleAppDidEnterBackground() {
        guard session != nil, (cloudDebounceTask != nil || hasPendingCloudUpload) else { return }
        cloudDebounceTask?.cancel()
        cloudDebounceTask = nil

        var bgTask: UIBackgroundTaskIdentifier = .invalid
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "LedgerCloudSync") {
            if bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }

        Task { [weak self] in
            defer {
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }
            guard let self else { return }
            await self.uploadCurrentSnapshot()
        }
    }

    private func scheduleCloudUpload() {
        cloudDebounceTask?.cancel()
        cloudDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.uploadCurrentSnapshot()
        }
    }

    private func uploadCurrentSnapshot() async {
        guard let currentSession = session else { return }
        syncState = .syncing
        do {
            let valid = try await authService.validSession(for: currentSession)
            if valid != currentSession {
                self.session = valid
            }
            let now = localUpdatedAt > Date(timeIntervalSince1970: 0) ? localUpdatedAt : Date()
            try await authService.upsertSnapshot(currentSnapshot(), updatedAt: now, session: valid)
            hasPendingCloudUpload = false
            syncState = .synced(Date())
        } catch {
            syncState = .error(error.localizedDescription)
        }
    }

    func syncWithCloud(manual: Bool, mergeOnConflict: Bool = false) async {
        guard let currentSession = session else {
            syncState = .localOnly
            return
        }
        if isSyncingCloud { return }
        isSyncingCloud = true
        defer { isSyncingCloud = false }

        let effectiveMerge = mergeOnConflict || hasPendingCloudUpload
        syncState = .syncing
        do {
            let valid = try await authService.validSession(for: currentSession)
            if valid != currentSession {
                self.session = valid
            }

            let remote = try await authService.fetchSnapshot(session: valid)

            if let remote {
                let remoteSnap = remote.snapshot
                let remoteDate = remote.updatedAt

                if !hasAnyLocalData {
                    // Empty local device -> restore from cloud immediately
                    var restored = remoteSnap
                    restored.updatedAt = remoteDate
                    applySnapshot(restored)
                    saveLocal(markDirty: false, triggerCloudSync: false)
                } else if effectiveMerge {
                    // First link / app launch / offline pending edits -> safe union merge so nothing is lost
                    let merged = Self.mergeSnapshots(local: currentSnapshot(), remote: remoteSnap, localDate: localUpdatedAt, remoteDate: remoteDate)
                    applySnapshot(merged)
                    saveLocal(markDirty: false, triggerCloudSync: false)
                    try await authService.upsertSnapshot(merged, updatedAt: merged.updatedAt, session: valid)
                } else if remoteDate > localUpdatedAt.addingTimeInterval(1.0) {
                    var restored = remoteSnap
                    restored.updatedAt = remoteDate
                    applySnapshot(restored)
                    saveLocal(markDirty: false, triggerCloudSync: false)
                } else if localUpdatedAt > remoteDate.addingTimeInterval(1.0) {
                    try await authService.upsertSnapshot(currentSnapshot(), updatedAt: localUpdatedAt, session: valid)
                }
            } else {
                // No cloud snapshot yet -> upload local data
                if localUpdatedAt == Date(timeIntervalSince1970: 0) {
                    localUpdatedAt = Date()
                }
                try await authService.upsertSnapshot(currentSnapshot(), updatedAt: localUpdatedAt, session: valid)
                saveLocal(markDirty: false, triggerCloudSync: false)
            }

            hasPendingCloudUpload = false
            hasCompletedInitialSync = true
            syncState = .synced(Date())
            if manual {
                haptic(.light)
                showToast("Синхронизировано с облаком")
            }
        } catch {
            syncState = .error(error.localizedDescription)
            if manual {
                showToast("Ошибка синхронизации: \(error.localizedDescription)")
            }
        }
    }

    private static func mergeSnapshots(
        local: LedgerDataSnapshot,
        remote: LedgerDataSnapshot,
        localDate: Date,
        remoteDate: Date
    ) -> LedgerDataSnapshot {
        let preferRemote = remoteDate > localDate

        var txMap: [String: TransactionItem] = [:]
        for item in (preferRemote ? local.transactions + remote.transactions : remote.transactions + local.transactions) {
            txMap[item.id] = item
        }

        var subMap: [String: SubscriptionItem] = [:]
        for item in (preferRemote ? local.subscriptions + remote.subscriptions : remote.subscriptions + local.subscriptions) {
            subMap[item.id] = item
        }

        var goalMap: [String: GoalItem] = [:]
        for item in (preferRemote ? local.goals + remote.goals : remote.goals + local.goals) {
            goalMap[item.id] = item
        }

        let mergedTx = Array(txMap.values).sorted { $0.date > $1.date }
        let mergedSubs = Array(subMap.values)
        let mergedGoals = Array(goalMap.values)

        let chosenBalance: Double
        if abs(local.baseBalance) > 0.001 && abs(remote.baseBalance) < 0.001 {
            chosenBalance = local.baseBalance
        } else if abs(remote.baseBalance) > 0.001 && abs(local.baseBalance) < 0.001 {
            chosenBalance = remote.baseBalance
        } else {
            chosenBalance = preferRemote ? remote.baseBalance : local.baseBalance
        }

        let cleanLocalNick = local.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRemoteNick = remote.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenNick: String
        if !cleanLocalNick.isEmpty && cleanRemoteNick.isEmpty {
            chosenNick = cleanLocalNick
        } else if cleanLocalNick.isEmpty && !cleanRemoteNick.isEmpty {
            chosenNick = cleanRemoteNick
        } else {
            chosenNick = preferRemote ? cleanRemoteNick : cleanLocalNick
        }

        let localHasAvatar = (local.avatarBase64?.isEmpty == false) || (local.avatarSymbol?.isEmpty == false)
        let remoteHasAvatar = (remote.avatarBase64?.isEmpty == false) || (remote.avatarSymbol?.isEmpty == false)
        let chosenAvatarBase64: String?
        let chosenAvatarSymbol: String?
        if localHasAvatar && !remoteHasAvatar {
            chosenAvatarBase64 = local.avatarBase64
            chosenAvatarSymbol = local.avatarSymbol
        } else if !localHasAvatar && remoteHasAvatar {
            chosenAvatarBase64 = remote.avatarBase64
            chosenAvatarSymbol = remote.avatarSymbol
        } else {
            chosenAvatarBase64 = preferRemote ? remote.avatarBase64 : local.avatarBase64
            chosenAvatarSymbol = preferRemote ? remote.avatarSymbol : local.avatarSymbol
        }

        return LedgerDataSnapshot(
            transactions: mergedTx,
            subscriptions: mergedSubs,
            goals: mergedGoals,
            baseBalance: chosenBalance,
            hideBalance: preferRemote ? remote.hideBalance : local.hideBalance,
            nickname: chosenNick,
            avatarBase64: chosenAvatarBase64,
            avatarSymbol: chosenAvatarSymbol,
            updatedAt: max(localDate, max(remoteDate, Date()))
        )
    }

    // MARK: - Profile Mutations

    func updateNickname(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        nickname = String(trimmed.prefix(28))
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.light)
        showToast(nickname.isEmpty ? "Никнейм сброшен" : "Никнейм сохранён")
    }

    func updateAvatarFromImageData(_ rawData: Data) {
        guard let prepared = Self.prepareCompressedAvatar(from: rawData) else {
            showToast("Не удалось обработать фото")
            return
        }
        avatarBase64 = prepared.base64
        avatarSymbol = nil
        avatarImage = prepared.image
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.medium)
        showToast("Аватарка обновлена")
    }

    func selectAvatarSymbol(_ symbol: String) {
        avatarSymbol = symbol
        avatarBase64 = nil
        avatarImage = nil
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.light)
        showToast("Аватарка обновлена")
    }

    func clearAvatar() {
        avatarBase64 = nil
        avatarSymbol = nil
        avatarImage = nil
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.light)
        showToast("Аватарка сброшена")
    }

    private static func decodeImage(fromBase64 raw: String?) -> UIImage? {
        guard let raw, !raw.isEmpty, let data = Data(base64Encoded: raw) else {
            return nil
        }
        return UIImage(data: data)
    }

    private static func prepareCompressedAvatar(from rawData: Data) -> (image: UIImage, base64: String)? {
        guard let original = UIImage(data: rawData) else { return nil }
        let targetSide: CGFloat = 256
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: format)
        let rendered = renderer.image { _ in
            UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1).setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: targetSide, height: targetSide))

            let srcSize = original.size
            guard srcSize.width > 0, srcSize.height > 0 else { return }
            let scale = max(targetSide / srcSize.width, targetSide / srcSize.height)
            let drawW = srcSize.width * scale
            let drawH = srcSize.height * scale
            let drawRect = CGRect(
                x: (targetSide - drawW) / 2.0,
                y: (targetSide - drawH) / 2.0,
                width: drawW,
                height: drawH
            )
            original.draw(in: drawRect)
        }

        var jpeg = rendered.jpegData(compressionQuality: 0.72)
        if let data = jpeg, data.count > 65_000 {
            jpeg = rendered.jpegData(compressionQuality: 0.52)
        }
        guard let finalData = jpeg else { return nil }
        return (rendered, finalData.base64EncodedString())
    }

    // MARK: - Mutations

    func setCurrentBalance(_ target: Double) {
        baseBalance = target - (totalIncome - totalExpense)
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.medium)
        showToast("Баланс обновлён: \(LedgerFormat.money(currentBalance))")
    }

    func adjustCurrentBalance(by delta: Double) {
        baseBalance += delta
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.light)
        showToast("Баланс: \(LedgerFormat.money(currentBalance))")
    }

    func togglePrivacy() {
        hideBalance.toggle()
        saveLocal(markDirty: true, triggerCloudSync: true)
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
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.medium)
        showToast("Операция добавлена")
    }

    func deleteTransaction(_ id: String) {
        transactions.removeAll { $0.id == id }
        saveLocal(markDirty: true, triggerCloudSync: true)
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
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.medium)
        showToast("Подписка добавлена")
    }

    func toggleSubscriptionActive(_ id: String) {
        guard let idx = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        subscriptions[idx].active.toggle()
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.light)
        showToast(subscriptions[idx].active ? "Подписка активна" : "Подписка на паузе")
    }

    func deleteSubscription(_ id: String) {
        subscriptions.removeAll { $0.id == id }
        saveLocal(markDirty: true, triggerCloudSync: true)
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
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.medium)
        showToast("Цель создана")
    }

    func contributeGoal(_ id: String, amount: Double) {
        guard amount > 0, let idx = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[idx].saved += amount
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.medium)
        showToast("Цель пополнена")
    }

    func deleteGoal(_ id: String) {
        goals.removeAll { $0.id == id }
        saveLocal(markDirty: true, triggerCloudSync: true)
        haptic(.light)
        showToast("Цель удалена")
    }

    // MARK: - Native Release Update Checker (itms-services:// OTA)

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
        let itms: String?
        if let directItms = manifest.itmsInstallUrl, !directItms.isEmpty {
            itms = directItms
        } else {
            itms = Self.makeItmsURL(plistURL: plistBase, version: manifest.version)
        }
        return NativeReleaseInfo(
            version: manifest.version,
            notes: manifest.notes ?? "Доступна новая сборка Ledger iOS",
            itmsURL: itms,
            downloadURL: manifest.signedIpaUrl ?? manifest.unsignedIpaUrl ?? manifest.releaseUrl ?? Self.defaultReleaseURL,
            releasePageURL: manifest.releaseUrl ?? Self.defaultReleaseURL
        )
    }

    private static func makeItmsURL(plistURL: String, version: String) -> String? {
        let targetPlist: String
        if plistURL.contains("/v\(version)/") {
            targetPlist = plistURL
        } else {
            let separator = plistURL.contains("?") ? "&" : "?"
            targetPlist = "\(plistURL)\(separator)v=\(version)"
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = targetPlist.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return "itms-services://?action=download-manifest&url=\(encoded)"
    }

    func startOTAUpdate(_ update: NativeReleaseInfo) {
        let primaryString = update.itmsURL ?? update.downloadURL
        guard let primaryURL = URL(string: primaryString) else {
            if let fallbackURL = URL(string: update.releasePageURL) {
                UIApplication.shared.open(fallbackURL, options: [:], completionHandler: nil)
            }
            return
        }

        UIApplication.shared.open(primaryURL, options: [:]) { [weak self] success in
            Task { @MainActor in
                guard let self else { return }
                if success {
                    self.availableUpdate = nil
                    self.showToast(
                        "Нажми «Установить» и сверни приложение — обновление скачается на экране «Домой»",
                        duration: 5.0
                    )
                } else {
                    if let fallbackURL = URL(string: update.releasePageURL) {
                        UIApplication.shared.open(fallbackURL, options: [:], completionHandler: nil)
                    }
                    self.showToast("Открываю страницу релиза для установки IPA", duration: 3.5)
                }
            }
        }
    }

    // MARK: - Helpers

    func showToast(_ message: String, duration: TimeInterval = 2.3) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
            toastMessage = message
        }
        let nanos = UInt64(max(0.5, duration) * 1_000_000_000)
        toastTask = Task {
            try? await Task.sleep(nanoseconds: nanos)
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
