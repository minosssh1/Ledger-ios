import Foundation

enum AppTab: Int, CaseIterable, Identifiable {
    case overview = 0
    case analytics = 1
    case plans = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .overview: return "Обзор"
        case .analytics: return "Аналитика"
        case .plans: return "Планы"
        }
    }

    var symbolName: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .analytics: return "chart.bar.xaxis"
        case .plans: return "clock.arrow.circlepath"
        }
    }
}

enum PlansSubTab: Int, CaseIterable, Identifiable {
    case subscriptions = 0
    case goals = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .subscriptions: return "Подписки"
        case .goals: return "Накопления"
        }
    }
}

enum TxType: String, Codable, CaseIterable, Identifiable {
    case expense
    case income

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expense: return "Расходы"
        case .income: return "Доходы"
        }
    }

    var singularTitle: String {
        switch self {
        case .expense: return "Расход"
        case .income: return "Доход"
        }
    }
}

enum SubPeriod: String, Codable, CaseIterable, Identifiable {
    case monthly
    case yearly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .monthly: return "Ежемесячно"
        case .yearly: return "Ежегодно"
        }
    }

    var shortSuffix: String {
        switch self {
        case .monthly: return "мес."
        case .yearly: return "год"
        }
    }
}

private enum LenientDecoding {
    static func string<K: CodingKey>(from container: KeyedDecodingContainer<K>, key: K, default defaultValue: String = "") -> String {
        if let str = try? container.decode(String.self, forKey: key) {
            return str
        }
        if let intVal = try? container.decode(Int.self, forKey: key) {
            return String(intVal)
        }
        return defaultValue
    }

    static func double<K: CodingKey>(from container: KeyedDecodingContainer<K>, key: K, default defaultValue: Double = 0) -> Double {
        if let val = try? container.decode(Double.self, forKey: key) {
            return val.isFinite ? val : defaultValue
        }
        if let intVal = try? container.decode(Int.self, forKey: key) {
            return Double(intVal)
        }
        if let str = try? container.decode(String.self, forKey: key),
           let parsed = LedgerFormat.parseAmount(str) {
            return parsed
        }
        return defaultValue
    }
}

struct TransactionItem: Identifiable, Codable, Equatable {
    let id: String
    var type: TxType
    var title: String
    var amount: Double
    var category: String
    var date: String

    init(
        id: String = UUID().uuidString,
        type: TxType,
        title: String,
        amount: Double,
        category: String,
        date: String
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.amount = amount
        self.category = category
        self.date = date
    }

    enum CodingKeys: String, CodingKey {
        case id, type, title, amount, category, date
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = LenientDecoding.string(from: c, key: .id, default: UUID().uuidString)
        self.id = id.isEmpty ? UUID().uuidString : id
        let rawType = LenientDecoding.string(from: c, key: .type, default: "expense")
        self.type = TxType(rawValue: rawType) ?? .expense
        self.title = LenientDecoding.string(from: c, key: .title, default: "Операция")
        self.amount = LenientDecoding.double(from: c, key: .amount, default: 0)
        let cat = LenientDecoding.string(from: c, key: .category, default: "Другое")
        self.category = cat.isEmpty ? "Другое" : cat
        self.date = LenientDecoding.string(from: c, key: .date, default: LedgerFormat.todayISO())
    }
}

struct SubscriptionItem: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var amount: Double
    var period: SubPeriod
    var nextDate: String
    var active: Bool
    var symbol: String?

    init(
        id: String = UUID().uuidString,
        name: String,
        amount: Double,
        period: SubPeriod,
        nextDate: String,
        active: Bool = true,
        symbol: String? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.period = period
        self.nextDate = nextDate
        self.active = active
        self.symbol = symbol
    }

    enum CodingKeys: String, CodingKey {
        case id, name, amount, period, nextDate, active, symbol
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = LenientDecoding.string(from: c, key: .id, default: UUID().uuidString)
        self.id = id.isEmpty ? UUID().uuidString : id
        self.name = LenientDecoding.string(from: c, key: .name, default: "Подписка")
        self.amount = LenientDecoding.double(from: c, key: .amount, default: 0)
        let rawPeriod = LenientDecoding.string(from: c, key: .period, default: "monthly")
        self.period = SubPeriod(rawValue: rawPeriod) ?? .monthly
        self.nextDate = LenientDecoding.string(from: c, key: .nextDate, default: LedgerFormat.todayISO())
        self.active = (try? c.decode(Bool.self, forKey: .active)) ?? true
        self.symbol = try? c.decodeIfPresent(String.self, forKey: .symbol)
    }
}

struct GoalItem: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var target: Double
    var saved: Double
    var note: String

    init(
        id: String = UUID().uuidString,
        name: String,
        target: Double,
        saved: Double,
        note: String = ""
    ) {
        self.id = id
        self.name = name
        self.target = target
        self.saved = saved
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case id, name, target, saved, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = LenientDecoding.string(from: c, key: .id, default: UUID().uuidString)
        self.id = id.isEmpty ? UUID().uuidString : id
        self.name = LenientDecoding.string(from: c, key: .name, default: "Цель")
        self.target = max(1, LenientDecoding.double(from: c, key: .target, default: 1))
        self.saved = max(0, LenientDecoding.double(from: c, key: .saved, default: 0))
        self.note = LenientDecoding.string(from: c, key: .note, default: "")
    }
}

struct LedgerDataSnapshot: Codable {
    var transactions: [TransactionItem]
    var subscriptions: [SubscriptionItem]
    var goals: [GoalItem]
    var baseBalance: Double
    var hideBalance: Bool
    var nickname: String
    var avatarBase64: String?
    var avatarSymbol: String?
    var updatedAt: Date

    init(
        transactions: [TransactionItem] = [],
        subscriptions: [SubscriptionItem] = [],
        goals: [GoalItem] = [],
        baseBalance: Double = 0,
        hideBalance: Bool = false,
        nickname: String = "",
        avatarBase64: String? = nil,
        avatarSymbol: String? = nil,
        updatedAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.transactions = transactions
        self.subscriptions = subscriptions
        self.goals = goals
        self.baseBalance = baseBalance
        self.hideBalance = hideBalance
        self.nickname = nickname
        self.avatarBase64 = avatarBase64
        self.avatarSymbol = avatarSymbol
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case transactions, subscriptions, goals, baseBalance, hideBalance, nickname, avatarBase64, avatarSymbol, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.transactions = (try? c.decode([TransactionItem].self, forKey: .transactions)) ?? []
        self.subscriptions = (try? c.decode([SubscriptionItem].self, forKey: .subscriptions)) ?? []
        self.goals = (try? c.decode([GoalItem].self, forKey: .goals)) ?? []
        self.baseBalance = LenientDecoding.double(from: c, key: .baseBalance, default: 0)
        self.hideBalance = (try? c.decode(Bool.self, forKey: .hideBalance)) ?? false
        self.nickname = LenientDecoding.string(from: c, key: .nickname, default: "")
        self.avatarBase64 = try? c.decodeIfPresent(String.self, forKey: .avatarBase64)
        self.avatarSymbol = try? c.decodeIfPresent(String.self, forKey: .avatarSymbol)
        if let date = try? c.decode(Date.self, forKey: .updatedAt) {
            self.updatedAt = date
        } else if let ts = try? c.decode(Double.self, forKey: .updatedAt) {
            self.updatedAt = Date(timeIntervalSince1970: ts)
        } else {
            self.updatedAt = Date(timeIntervalSince1970: 0)
        }
    }
}

struct AvatarPreset: Identifiable, Hashable {
    let id: String
    let symbol: String
    let label: String

    static let catalog: [AvatarPreset] = [
        AvatarPreset(id: "person", symbol: "person.fill", label: "Профиль"),
        AvatarPreset(id: "bolt", symbol: "bolt.fill", label: "Энергия"),
        AvatarPreset(id: "flame", symbol: "flame.fill", label: "Огонь"),
        AvatarPreset(id: "crown", symbol: "crown.fill", label: "Статус"),
        AvatarPreset(id: "diamond", symbol: "diamond.fill", label: "Кристалл"),
        AvatarPreset(id: "moon", symbol: "moon.stars.fill", label: "Ночь"),
        AvatarPreset(id: "sparkles", symbol: "sparkles", label: "Искры"),
        AvatarPreset(id: "leaf", symbol: "leaf.fill", label: "Рост"),
        AvatarPreset(id: "game", symbol: "gamecontroller.fill", label: "Игра"),
        AvatarPreset(id: "headphones", symbol: "headphones", label: "Музыка")
    ]
}

enum SyncState: Equatable {
    case localOnly
    case syncing
    case synced(Date)
    case error(String)
}

struct SubscriptionPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let defaultPrice: Double
    let period: SubPeriod
    let symbol: String

    static let catalog: [SubscriptionPreset] = [
        SubscriptionPreset(id: "spotify", name: "Spotify", defaultPrice: 185, period: .monthly, symbol: "music.note"),
        SubscriptionPreset(id: "youtube", name: "YouTube Premium", defaultPrice: 99, period: .monthly, symbol: "play.rectangle.fill"),
        SubscriptionPreset(id: "apple_music", name: "Apple Music", defaultPrice: 199, period: .monthly, symbol: "headphones"),
        SubscriptionPreset(id: "apple_one", name: "Apple One", defaultPrice: 420, period: .monthly, symbol: "apple.logo"),
        SubscriptionPreset(id: "icloud", name: "iCloud+ 200 ГБ", defaultPrice: 115, period: .monthly, symbol: "icloud.fill"),
        SubscriptionPreset(id: "netflix", name: "Netflix", defaultPrice: 299, period: .monthly, symbol: "film.fill"),
        SubscriptionPreset(id: "telegram", name: "Telegram Premium", defaultPrice: 169, period: .monthly, symbol: "paperplane.fill"),
        SubscriptionPreset(id: "chatgpt", name: "ChatGPT Plus", defaultPrice: 840, period: .monthly, symbol: "sparkles"),
        SubscriptionPreset(id: "megogo", name: "Megogo", defaultPrice: 199, period: .monthly, symbol: "tv.fill"),
        SubscriptionPreset(id: "gamepass", name: "Game Pass / PS+", defaultPrice: 349, period: .monthly, symbol: "gamecontroller.fill")
    ]
}

struct DayBarData: Identifiable, Equatable {
    let id: Int
    let isoDate: String
    let shortLabel: String
    let amount: Double
}

struct CategoryTotal: Identifiable, Equatable {
    let id: String
    let name: String
    let amount: Double
}

struct NativeReleaseInfo: Equatable {
    let version: String
    let notes: String
    let itmsURL: String?
    let downloadURL: String
    let releasePageURL: String
}

enum LedgerFormat {
    static let expenseCategories = ["Продукты", "Транспорт", "Жильё", "Развлечения", "Здоровье", "Покупки", "Перевод", "Другое"]
    static let incomeCategories = ["Зарплата", "Перевод", "Другое", "Покупки", "Развлечения"]
    static let allCategories = ["Продукты", "Транспорт", "Жильё", "Развлечения", "Здоровье", "Зарплата", "Покупки", "Перевод", "Другое"]

    private static let isoFormatter: DateFormatter = {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = .current
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private static let ruDisplayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "d MMM yyyy"
        return df
    }()

    private static let ruTodayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "E, d MMM"
        return df
    }()

    private static let ruWeekdayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "EEE"
        return df
    }()

    private static let wholeNumberFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = " "
        nf.decimalSeparator = ","
        nf.maximumFractionDigits = 0
        nf.minimumFractionDigits = 0
        return nf
    }()

    private static let decimalNumberFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = " "
        nf.decimalSeparator = ","
        nf.maximumFractionDigits = 2
        nf.minimumFractionDigits = 0
        return nf
    }()

    static func money(_ value: Double) -> String {
        let clean = value.isFinite ? value : 0
        let absVal = abs(clean)
        let isWhole = abs(absVal.rounded() - absVal) < 0.005
        let formatter = isWhole ? wholeNumberFormatter : decimalNumberFormatter
        let formatted = formatter.string(from: NSNumber(value: absVal)) ?? String(Int(absVal.rounded()))
        return clean < -0.005 ? "−₴\(formatted)" : "₴\(formatted)"
    }

    static func signedMoney(_ value: Double, isIncome: Bool) -> String {
        let absVal = abs(value.isFinite ? value : 0)
        return (isIncome ? "+" : "−") + money(absVal)
    }

    static func todayISO() -> String {
        isoFormatter.string(from: Date())
    }

    static func isoDate(daysAgo: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        return isoFormatter.string(from: date)
    }

    static func iso(from date: Date) -> String {
        isoFormatter.string(from: date)
    }

    static func date(from iso: String) -> Date {
        isoFormatter.date(from: iso) ?? Date()
    }

    static func displayDate(_ iso: String) -> String {
        guard let d = isoFormatter.date(from: iso) else { return "Без даты" }
        return ruDisplayFormatter.string(from: d)
    }

    static func shortWeekday(for date: Date) -> String {
        let raw = ruWeekdayFormatter.string(from: date).replacingOccurrences(of: ".", with: "")
        guard let first = raw.first else { return raw }
        return first.uppercased() + raw.dropFirst()
    }

    static func headerToday() -> String {
        let raw = ruTodayFormatter.string(from: Date()).replacingOccurrences(of: ".", with: "")
        guard let first = raw.first else { return raw }
        return first.uppercased() + raw.dropFirst()
    }

    static func parseAmount(_ raw: String) -> Double? {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty, let value = Double(normalized), value.isFinite else {
            return nil
        }
        return value
    }

    static func pluralSubs(_ count: Int) -> String {
        let absVal = abs(count) % 100
        let last = absVal % 10
        if absVal > 10 && absVal < 20 { return "\(count) активных подписок" }
        if last == 1 { return "\(count) активная подписка" }
        if last >= 2 && last <= 4 { return "\(count) активные подписки" }
        return "\(count) активных подписок"
    }

    static func categorySymbol(_ category: String, type: TxType) -> String {
        if type == .income { return "arrow.down.left" }
        let lower = category.lowercased()
        if lower.contains("продукт") { return "cart.fill" }
        if lower.contains("транспорт") { return "car.fill" }
        if lower.contains("жиль") { return "house.fill" }
        if lower.contains("развлеч") { return "music.note" }
        if lower.contains("здоров") { return "heart.fill" }
        if lower.contains("зарплат") { return "banknote.fill" }
        if lower.contains("покуп") { return "bag.fill" }
        if lower.contains("перевод") { return "arrow.left.arrow.right" }
        return "circle.grid.2x2"
    }
}
