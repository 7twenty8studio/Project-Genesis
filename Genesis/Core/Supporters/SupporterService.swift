import Foundation
import Observation
import StoreKit

/// Supporting Versely (VRS-26): the Founder's pass and tips, bought through
/// the App Store, and the seal they give.
///
/// The seal is the higher of two answers: this Apple Account's purchases
/// (StoreKit's `Transaction.all`, which lists tips too because Info.plist
/// sets SKIncludeConsumableInAppPurchaseHistory) and the signed-in account's
/// (public.my_supporter(), so a Founder is one on every device they sign in
/// on). The purchases are sent to supporter-sync whenever they or the account
/// change. The last answers are kept, so Leather Bound doesn't flicker off
/// while StoreKit loads. Being a Founder unlocks Leather Bound and the
/// Founders' app icon (`EntitlementService.setFounder`); Premium never does.
@MainActor
@Observable
final class SupporterService {
    enum PurchaseOutcome: Equatable {
        case purchased(SupportProduct)
        case pending
        case cancelled
        case failed(String)
    }

    /// From this Apple Account's purchases.
    private(set) var storeLevel: SupporterLevel?
    /// From the signed-in account (nil when signed out).
    private(set) var accountLevel: SupporterLevel?
    /// True once StoreKit has answered at least once this launch.
    private(set) var hasLoaded = false
    private(set) var products: [Product] = []
    private(set) var isPurchasing = false
    /// The signed-in supporter's choices (both off until they turn them on).
    private(set) var choices = SupporterChoices()
    /// Every seal this Apple Account's purchases give, and the account's.
    private(set) var storeHeld: Set<SupporterLevel> = []
    private(set) var accountHeld: Set<SupporterLevel> = []
    /// Which seals to show when both are held (nil: not chosen, both show).
    private(set) var sealChoice: SealChoice?

    var level: SupporterLevel? {
        if isOverridden { return override }
        return SupporterLevel.best(storeLevel, accountLevel)
    }

    var isFounder: Bool { level == .founder }

    /// Every seal held: a Founder who also tipped holds gold and copper.
    var held: Set<SupporterLevel> {
        if isOverridden { return overrideHeld }
        var held = storeHeld.union(accountHeld)
        if let level { held.insert(level) }
        return held
    }

    /// The seals shown beside the person's name, gold first.
    var shownSeals: [SupporterLevel] { SealChoice.seals(held: held, choice: sealChoice) }

    /// Both seals are held, so the person picks which to show.
    var canChooseSeal: Bool { held.count > 1 }

    /// Told whenever the seal may have changed (GenesisApp tells
    /// EntitlementService whether Leather Bound is unlocked).
    @ObservationIgnored var onChange: (@MainActor (SupporterLevel?) -> Void)?
    @ObservationIgnored var accountID: @MainActor () -> UUID? = { nil }
    @ObservationIgnored var accessToken: @MainActor () async -> String? = { nil }

    @ObservationIgnored private let backend: (any SupporterBackend)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let override: SupporterLevel?
    @ObservationIgnored private let isOverridden: Bool
    @ObservationIgnored private let overrideHeld: Set<SupporterLevel>
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var signedTransactions: [String] = []
    @ObservationIgnored private var transactionIDs: [String] = []
    @ObservationIgnored private var lastAccountCheck: (account: UUID, date: Date)?

    private static let storeKey = "supporter.storeLevel"
    private static let accountKey = "supporter.accountLevel"
    private static let accountOwnerKey = "supporter.accountLevel.owner"
    private static let syncKey = "supporter.serverSync"
    private static let storeHeldKey = "supporter.storeHeld"
    private static let accountHeldKey = "supporter.accountHeld"
    private static let sealChoiceKey = "supporter.sealChoice"
    /// The account's seal is asked again after this long (or on sign-in, a purchase).
    private static let accountInterval: TimeInterval = 6 * 60 * 60

    /// - Parameters:
    ///   - overridden: UI tests: the seal is `override` (nil for none) and
    ///     StoreKit and the server are never asked.
    ///   - overrideAlsoTipped: UI tests: a Founder who also tipped (both seals).
    init(backend: (any SupporterBackend)?, defaults: UserDefaults = .standard, overridden: Bool = false, override: SupporterLevel? = nil, overrideAlsoTipped: Bool = false) {
        self.backend = backend
        self.defaults = defaults
        self.isOverridden = overridden
        self.override = override
        var overrideHeld: Set<SupporterLevel> = override.map { [$0] } ?? []
        if overrideAlsoTipped, override != nil { overrideHeld.insert(.supporter) }
        self.overrideHeld = overrideHeld
        storeLevel = defaults.string(forKey: Self.storeKey).flatMap(SupporterLevel.init(rawValue:))
        accountLevel = defaults.string(forKey: Self.accountKey).flatMap(SupporterLevel.init(rawValue:))
        storeHeld = Self.readHeld(defaults.string(forKey: Self.storeHeldKey))
        accountHeld = Self.readHeld(defaults.string(forKey: Self.accountHeldKey))
        sealChoice = defaults.string(forKey: Self.sealChoiceKey).flatMap(SealChoice.init(rawValue:))
        if overridden {
            hasLoaded = true
            if override != nil { choices.supporterSince = .now }
            if override == .founder { choices.founderSince = .now }
        }
    }

    /// Starts listening for transactions and loads the current state.
    func start() {
        onChange?(level)
        guard !isOverridden, updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case let .verified(transaction) = result, SupportProduct.ids.contains(transaction.productID) {
                    await transaction.finish()
                    await self?.refresh()
                }
            }
        }
        Task {
            await refresh()
            await loadProducts()
        }
    }

    // MARK: Store

    func product(_ id: SupportProduct) -> Product? {
        products.first { $0.id == id.rawValue }
    }

    /// The App Store's price, or the US price until it answers.
    func displayPrice(_ id: SupportProduct) -> String {
        if let product = product(id) { return product.displayPrice }
        return id.fallbackPrice.formatted(.currency(code: "USD"))
    }

    func loadProducts() async {
        guard !isOverridden else { return }
        do {
            products = try await Product.products(for: SupportProduct.ids)
        } catch {
            CrashReporter.record(error, context: "StoreKit support products")
        }
    }

    func purchase(_ id: SupportProduct) async -> PurchaseOutcome {
        if isOverridden { return .purchased(id) }
        if products.isEmpty { await loadProducts() }
        guard let product = product(id) else {
            return .failed(String(localized: "The App Store isn't available right now. Please try again later."))
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let options: Set<Product.PurchaseOption> = accountID().map { [.appAccountToken($0)] } ?? []
            switch try await product.purchase(options: options) {
            case let .success(verification):
                guard case let .verified(transaction) = verification else {
                    return .failed(String(localized: "The purchase couldn't be verified."))
                }
                await transaction.finish()
                await refresh(forceSync: true)
                return .purchased(id)
            case .pending:
                return .pending
            case .userCancelled:
                return .cancelled
            @unknown default:
                return .cancelled
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Restores purchases made with this Apple Account; true when there's a seal.
    func restore() async -> Bool {
        guard !isOverridden else { return level != nil }
        do {
            try await AppStore.sync()
        } catch {
            return false
        }
        await refresh(forceSync: true)
        return level != nil
    }

    /// Re-reads this Apple Account's support purchases, then tells the server
    /// when they changed and asks for the account's seal.
    func refresh(forceSync: Bool = false) async {
        guard !isOverridden else { return }
        var ids: [String] = []
        var founder: [String] = []
        var tips: [(date: Date, jws: String)] = []
        var transactions: [String] = []
        for await result in Transaction.all {
            guard case let .verified(transaction) = result,
                  SupportProduct.ids.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            ids.append(transaction.productID)
            transactions.append(String(transaction.id))
            if transaction.productID == SupportProduct.founder.rawValue {
                founder.append(result.jwsRepresentation)
            } else {
                tips.append((transaction.purchaseDate, result.jwsRepresentation))
            }
        }
        storeLevel = SupporterLevel.from(productIDs: ids)
        defaults.set(storeLevel?.rawValue, forKey: Self.storeKey)
        storeHeld = SupporterLevel.held(productIDs: ids)
        defaults.set(Self.writeHeld(storeHeld), forKey: Self.storeHeldKey)
        // The pass first, then the newest tips: the server takes 50 at most.
        signedTransactions = Array((founder + tips.sorted { $0.date > $1.date }.map { $0.jws }).prefix(50))
        transactionIDs = transactions
        hasLoaded = true
        onChange?(level)
        await syncWithServer(force: forceSync)
        await refreshAccount(force: forceSync)
    }

    // MARK: The account

    /// Sends the purchases to supporter-sync when they or the account changed.
    func syncWithServer(force: Bool = false) async {
        guard let backend, !isOverridden else { return }
        let account = accountID()
        guard SupporterSyncPolicy.shouldSync(account: account, transactionIDs: transactionIDs, last: defaults.string(forKey: Self.syncKey), force: force),
              let account, let token = await accessToken() else { return }
        guard let reply = await backend.sync(signedTransactions: signedTransactions, accessToken: token) else { return }
        defaults.set(SupporterSyncPolicy.fingerprint(account: account, transactionIDs: transactionIDs), forKey: Self.syncKey)
        setAccountLevel(reply.level, for: account)
    }

    /// Asks for the signed-in account's seal and choices (at most every six
    /// hours unless `force`); signed out, the account's seal is forgotten.
    func refreshAccount(force: Bool = false, now: Date = .now) async {
        guard !isOverridden else { return }
        guard let account = accountID() else {
            setAccountLevel(nil, for: nil)
            choices = SupporterChoices()
            return
        }
        if defaults.string(forKey: Self.accountOwnerKey) != account.uuidString {
            // Another account: its own seal, not the last one's.
            setAccountLevel(nil, for: account)
        }
        if !force, let last = lastAccountCheck, last.account == account, now.timeIntervalSince(last.date) < Self.accountInterval { return }
        guard let backend, let token = await accessToken() else { return }
        do {
            let mine = try await backend.mine(accessToken: token)
            lastAccountCheck = (account, now)
            setAccountLevel(mine.level, for: account)
            choices = mine.choices
        } catch {
            // Offline, or the migration isn't there yet: keep what we knew.
        }
        if let seals = try? await backend.heldSeals(accessToken: token) {
            setAccountHeld(seals.held)
            // The account's choice wins, so every device and group agrees.
            if let choice = seals.choice { setSealChoiceLocally(choice) }
        }
    }

    /// Chooses which seals show when both are held: on this device at once,
    /// and on the account (for its groups) when signed in. Throws with a
    /// message to show when the account couldn't be told.
    func chooseSeal(_ choice: SealChoice) async throws {
        setSealChoiceLocally(choice)
        guard !isOverridden, accountID() != nil, let backend, let token = await accessToken() else { return }
        do {
            try await backend.setSealChoice(choice, accessToken: token)
        } catch {
            throw SupporterError.couldNotSave
        }
    }

    private func setSealChoiceLocally(_ choice: SealChoice) {
        sealChoice = choice
        defaults.set(choice.rawValue, forKey: Self.sealChoiceKey)
    }

    private func setAccountHeld(_ held: Set<SupporterLevel>) {
        accountHeld = held
        defaults.set(Self.writeHeld(held), forKey: Self.accountHeldKey)
    }

    private static func readHeld(_ text: String?) -> Set<SupporterLevel> {
        Set((text ?? "").split(separator: ",").compactMap { SupporterLevel(rawValue: String($0)) })
    }

    private static func writeHeld(_ held: Set<SupporterLevel>) -> String {
        held.map(\.rawValue).sorted().joined(separator: ",")
    }

    private func setAccountLevel(_ level: SupporterLevel?, for account: UUID?) {
        if account == nil || defaults.string(forKey: Self.accountOwnerKey) != account?.uuidString {
            // Signed out, or another account: not the last one's seals.
            setAccountHeld([])
        }
        accountLevel = level
        defaults.set(level?.rawValue, forKey: Self.accountKey)
        defaults.set(account?.uuidString, forKey: Self.accountOwnerKey)
        onChange?(self.level)
    }

    /// Saves what the supporter chose to show. Throws with a message to show.
    func setChoices(showInGroups: Bool, thankYou: Bool, thankYouName: String?) async throws {
        if isOverridden {
            choices.showInGroups = showInGroups
            choices.thankYou = thankYou
            choices.thankYouName = thankYouName
            return
        }
        guard let backend, let token = await accessToken() else {
            throw SupporterError.signInRequired
        }
        do {
            try await backend.setChoices(showInGroups: showInGroups, thankYou: thankYou, thankYouName: thankYouName, accessToken: token)
        } catch let SupabaseError.http(_, message) where message.contains("another name") {
            throw SupporterError.nameNotAllowed
        } catch {
            throw SupporterError.couldNotSave
        }
        choices.showInGroups = showInGroups
        choices.thankYou = thankYou
        choices.thankYouName = thankYouName
    }

    /// The seals a group's members chose to show there, gold first (empty
    /// offline).
    func seals(in group: UUID) async -> [UUID: [SupporterLevel]] {
        if isOverridden {
            guard !shownSeals.isEmpty, choices.showInGroups, let me = accountID() else { return [:] }
            return [me: shownSeals]
        }
        guard let backend, let token = await accessToken() else { return [:] }
        return (try? await backend.seals(in: group, accessToken: token)) ?? [:]
    }

    /// The Founders' Thank You list; nil when it couldn't be loaded.
    func thankYouList() async -> [FounderName]? {
        if isOverridden {
            guard choices.thankYou, let name = choices.thankYouName else { return [] }
            return [FounderName(name: name, since: choices.founderSince)]
        }
        guard let backend else { return nil }
        return try? await backend.thankYou(accessToken: await accessToken())
    }
}

enum SupporterError: LocalizedError, Equatable {
    case signInRequired
    case nameNotAllowed
    case couldNotSave

    var errorDescription: String? {
        switch self {
        case .signInRequired: String(localized: "Sign in to choose this.")
        case .nameNotAllowed: String(localized: "Please choose another name.")
        case .couldNotSave: String(localized: "That couldn't be saved. Please try again.")
        }
    }
}
