import Foundation

/// Supporting Versely (VRS-26): the Founder's pass, bought once, and three
/// tips. Separate from Premium: they unlock nothing Premium has, and Premium
/// never includes them. In-app only through the App Store (guideline 3.1.1).
enum SupportProduct: String, CaseIterable, Identifiable, Sendable {
    case founder = "com.7twenty8studio.versely.founder"
    case tipSmall = "com.7twenty8studio.versely.tip.small"
    case tipMedium = "com.7twenty8studio.versely.tip.medium"
    case tipLarge = "com.7twenty8studio.versely.tip.large"

    var id: String { rawValue }

    static let ids: Set<String> = Set(allCases.map(\.rawValue))
    static let tips: [SupportProduct] = [.tipSmall, .tipMedium, .tipLarge]

    var isTip: Bool { self != .founder }

    /// Shown until the App Store answers (US prices, owner, 30 November 2026).
    var fallbackPrice: Decimal {
        switch self {
        case .founder: Decimal(string: "19.99")!
        case .tipSmall: Decimal(string: "2.99")!
        case .tipMedium: Decimal(string: "6.99")!
        case .tipLarge: Decimal(string: "14.99")!
        }
    }

    var title: String {
        switch self {
        case .founder: String(localized: "Founder's Pass")
        case .tipSmall: String(localized: "Small Tip")
        case .tipMedium: String(localized: "Generous Tip")
        case .tipLarge: String(localized: "Big Tip")
        }
    }

    var symbol: String {
        switch self {
        case .founder: "seal.fill"
        case .tipSmall: "cup.and.saucer.fill"
        case .tipMedium: "gift.fill"
        case .tipLarge: "heart.fill"
        }
    }
}

/// A supporter's seal: gold for Founders, copper for anyone who tipped. No
/// numbering (owner, 30 November 2026).
enum SupporterLevel: String, Codable, Comparable, Sendable {
    case supporter, founder

    private var rank: Int { self == .founder ? 1 : 0 }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    /// The seal the unrefunded purchases give: the pass makes a Founder, any
    /// tip a Supporter.
    static func from(productIDs: some Sequence<String>) -> SupporterLevel? {
        var level: SupporterLevel?
        for id in productIDs {
            guard let product = SupportProduct(rawValue: id) else { continue }
            if product == .founder { return .founder }
            level = .supporter
        }
        return level
    }

    /// Every seal the purchases give: a Founder who also tipped holds both.
    static func held(productIDs: some Sequence<String>) -> Set<SupporterLevel> {
        var held: Set<SupporterLevel> = []
        for id in productIDs {
            guard let product = SupportProduct(rawValue: id) else { continue }
            held.insert(product == .founder ? .founder : .supporter)
        }
        return held
    }

    /// The higher of two seals (this Apple Account's and the account's).
    static func best(_ first: SupporterLevel?, _ second: SupporterLevel?) -> SupporterLevel? {
        switch (first, second) {
        case let (first?, second?): max(first, second)
        case let (first?, nil): first
        case (nil, let second): second
        }
    }

    var title: String {
        switch self {
        case .founder: String(localized: "Founder")
        case .supporter: String(localized: "Supporter")
        }
    }

    /// The seal's picture (built by Tools/Supporters/make_supporter_art.py).
    var sealImage: String {
        switch self {
        case .founder: "FounderSeal"
        case .supporter: "SupporterSeal"
        }
    }
}

/// Which seals a supporter shows when they hold both (a Founder who also
/// tipped): the gold, the copper, or both, gold first. Until they choose,
/// both show. Kept on the device and, signed in, on the account
/// (supporters.shown_seal), so their groups see the same.
enum SealChoice: String, CaseIterable, Identifiable, Sendable {
    case founder, supporter, both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .founder: String(localized: "Gold")
        case .supporter: String(localized: "Copper")
        case .both: String(localized: "Both")
        }
    }

    /// The seals shown, gold first: the choice among those held, or every
    /// seal held until one is chosen.
    static func seals(held: Set<SupporterLevel>, choice: SealChoice?) -> [SupporterLevel] {
        let ordered = [SupporterLevel.founder, .supporter].filter(held.contains)
        guard ordered.count > 1 else { return ordered }
        switch choice {
        case .founder: return [.founder]
        case .supporter: return [.supporter]
        case .both, nil: return ordered
        }
    }
}

/// What the signed-in supporter chose to show, and since when they've
/// supported (public.my_supporter()). Both choices start off.
struct SupporterChoices: Equatable, Sendable {
    var showInGroups = false
    var thankYou = false
    var thankYouName: String?
    var supporterSince: Date?
    var founderSince: Date?
}

/// One name in the Founders' Thank You list.
struct FounderName: Identifiable, Equatable, Sendable {
    let name: String
    let since: Date?
    var id: String { "\(name)|\(since?.timeIntervalSince1970 ?? 0)" }
}

/// The name a Founder gives for the Thank You list: trimmed, at most 40
/// characters (as the database checks), nil when empty.
enum ThankYouName {
    static let maxLength = 40

    static func cleaned(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxLength))
    }

    /// A suggestion from the account's name: the first name and the last
    /// name's initial ("Maria G."), or the one name there is.
    static func suggestion(from fullName: String?) -> String {
        let parts = (fullName ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = parts.first else { return "" }
        guard parts.count > 1, let initial = parts.last?.first else { return first }
        return "\(first) \(initial)."
    }
}

/// When the server is told about this Apple Account's support purchases
/// (supporter-sync): whenever they or the account change, else not again.
enum SupporterSyncPolicy {
    static func fingerprint(account: UUID, transactionIDs: [String]) -> String {
        "\(account.uuidString.lowercased())|\(transactionIDs.sorted().joined(separator: ","))"
    }

    static func shouldSync(account: UUID?, transactionIDs: [String], last: String?, force: Bool) -> Bool {
        guard let account, !transactionIDs.isEmpty else { return false }
        return force || last != fingerprint(account: account, transactionIDs: transactionIDs)
    }
}
