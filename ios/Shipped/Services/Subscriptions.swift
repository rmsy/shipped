// Subscriptions.swift
// The subscription (#52): what the plans cost, buying and restoring them,
// and keeping the state in the shared store, where the lock and the
// extensions read it. RevenueCat runs here, in the main app only.
import Foundation
import RevenueCat
import SharedKit
import StoreKit

/// The two plans, by their App Store product IDs (#51).
enum Plan: String, CaseIterable, Sendable {
    case yearly
    case monthly

    var productID: String { "me.isaacmoore.shipped.\(rawValue)" }

    init?(productID: String) {
        guard let plan = Self.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = plan
    }
}

/// How long a billing period or a free trial lasts, as the store gives it.
struct PlanPeriod: Equatable, Sendable {
    enum Unit: Sendable {
        case day, week, month, year
    }

    let value: Int
    let unit: Unit

    /// The length in days, for days and weeks; nil for months and years,
    /// whose length varies.
    var days: Int? {
        switch unit {
        case .day: return value
        case .week: return value * 7
        case .month, .year: return nil
        }
    }

    /// When a period that starts at `start` ends.
    func end(from start: Date, calendar: Calendar = .current) -> Date? {
        let component: Calendar.Component
        switch unit {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        }
        return calendar.date(byAdding: component, value: value, to: start)
    }
}

/// A plan as the store sells it to this user today. Every price comes from
/// the store, in the user's currency.
struct PlanOffer: Equatable, Sendable, Identifiable {
    let plan: Plan
    /// The billed price, formatted by the store ("$29.99").
    let price: String
    /// How often it is billed.
    let period: PlanPeriod
    /// The free trial this user would get; nil if the plan has none or
    /// they already had it.
    let trial: PlanPeriod?

    var id: Plan { plan }
}

/// How a purchase ended, short of an error.
enum PurchaseOutcome: Equatable, Sendable {
    /// Bought: the subscription as it stands now.
    case purchased(SubscriptionState)
    case cancelled
    /// Waiting for someone to approve it (Ask to Buy) or for a payment
    /// step. The state comes later, through `stateChanges()`.
    case pending
}

enum PurchaseError: Error, Equatable {
    /// The store sold no plans, or not this one.
    case noPlans
    /// The App Store's answer didn't verify.
    case unverified
    /// The user cancelled, as the App Store's sign-in on restoring.
    case cancelled
}

/// Where plans are bought: RevenueCat, StoreKit directly (when there's no
/// RevenueCat key, and in UI tests), or a fixture in debug builds.
@MainActor
protocol PurchaseBackend: AnyObject {
    /// The plans as last loaded, so a paywall shown again draws at once.
    var loadedOffers: [PlanOffer]? { get }
    func offers() async throws -> [PlanOffer]
    func purchase(_ plan: Plan) async throws -> PurchaseOutcome
    func restore() async throws -> SubscriptionState
    func currentState() async throws -> SubscriptionState
    /// Yields the state each time the store reports a change, such as a
    /// renewal or an approved Ask to Buy. Each call is a new listener.
    func stateChanges() -> AsyncStream<SubscriptionState>
}

/// The subscription service the app runs once, at launch. It reads the
/// state from the store's backend, follows its changes, and keeps it in the
/// shared store: on every change it writes it, then decides the lock.
/// Extensions read the store, never RevenueCat.
@MainActor
final class Subscriptions {
    static let shared = Subscriptions()

    /// Set once `start` has run; nil in previews, tests and launches on
    /// fixtures, which then write nothing.
    private(set) var backend: PurchaseBackend?
    private let open: () throws -> SharedStore
    private let reminder: TrialReminder
    /// When the newest state recorded was read. A slower answer to an older
    /// question (the launch read, finishing after a purchase) must not undo
    /// a newer one. A read is stamped when it was asked; a purchase or a
    /// restore when the App Store answered, since its sheet can stay up.
    private var newestAsked: Date?

    init(open: @escaping () throws -> SharedStore = { try SharedStore.open() }, reminder: TrialReminder = .current) {
        self.open = open
        self.reminder = reminder
    }

    /// At launch: RevenueCat if this build has its key (StoreKit directly
    /// if not), then the state once, then every change.
    func start() {
        guard backend == nil else { return }
        if let key = RevenueCatKey.current, !RevenueCatKey.usesStoreKitDirectly {
            start(with: RevenueCatBackend(apiKey: key))
        } else {
            start(with: StoreKitBackend())
        }
    }

    func start(with backend: PurchaseBackend) {
        guard self.backend == nil else { return }
        self.backend = backend
        // Listening first, so a change during the first read isn't lost.
        let changes = backend.stateChanges()
        Task { [weak self] in
            // Offline, the store keeps the last state read.
            if let state = try? await backend.currentState() { self?.record(state) }
            for await state in changes {
                self?.record(state)
            }
        }
    }

    /// Keeps `state` in the shared store if its standing changed, then
    /// decides the lock, and drops the trial reminder once there's no
    /// trial. Does nothing before `start`. Returns whether it wrote.
    @discardableResult
    func record(_ state: SubscriptionState) -> Bool {
        guard backend != nil else { return false }
        if let newestAsked, state.checkedAt < newestAsked { return false }
        newestAsked = state.checkedAt
        do {
            let store = try open()
            let changed = try store.update(.subscription) { current -> Bool in
                if let current, current.hasSameStanding(as: state) { return false }
                current = state
                return true
            }
            guard changed else { return false }
            if state.status != .trial { reminder.cancel() }
            _ = try? LockEnforcer.run(.settingsChanged, store: store)
            return true
        } catch {
            // The next launch or change reads it again.
            return false
        }
    }
}

extension SubscriptionState {
    /// The same status and dates, whenever each was read.
    func hasSameStanding(as other: SubscriptionState) -> Bool {
        status == other.status && expiresAt == other.expiresAt && gracePeriodEndsAt == other.gracePeriodEndsAt
    }

    /// Whether Shipped works on it now: a trial, an active subscription or
    /// a payment problem inside Apple's grace period.
    func works(at now: Date) -> Bool {
        !SubscriptionLapse.hasEnded(self, at: now)
    }
}

// MARK: - The RevenueCat key

/// RevenueCat's public SDK key, kept the way the Firebase configuration
/// is: a plist in the app's bundle (`Features/Paywall/RevenueCat-Info.plist`,
/// key `PublicSDKKey`). It is a public key, made to ship inside the app.
enum RevenueCatKey {
    static var current: String? { key(in: .main) }

    static func key(in bundle: Bundle) -> String? {
        guard let url = bundle.url(forResource: "RevenueCat-Info", withExtension: "plist"),
              let values = NSDictionary(contentsOf: url),
              let key = values["PublicSDKKey"] as? String else { return nil }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// `-storeKit`, in a debug build: StoreKit directly, with the scheme's
    /// StoreKit test file, as the UI tests buy.
    static var usesStoreKitDirectly: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-storeKit")
        #else
        return false
        #endif
    }
}

// MARK: - From the store's answers to the state

/// What RevenueCat says of the entitlement, as plain values.
struct EntitlementFacts: Equatable, Sendable {
    var isActive: Bool
    var isTrial: Bool
    /// Nil for a lifetime grant, such as a tester's promotional access.
    var expiresAt: Date?
    var billingIssueDetectedAt: Date?
    var unsubscribeDetectedAt: Date?
}

/// What StoreKit says of one subscription in the group, as plain values.
struct RenewalFacts: Equatable, Sendable {
    /// Worst first.
    enum Standing: Comparable, Sendable {
        case expired, revoked, billingRetry, gracePeriod, subscribed
    }

    var standing: Standing
    var expiresAt: Date?
    var gracePeriodEndsAt: Date?
    var isFreeTrial: Bool
}

/// The contract's state from each backend's answer. Pure.
enum SubscriptionMapping {
    /// From RevenueCat's entitlement; nil if this user never had it.
    ///
    /// During Apple's billing grace period the entitlement stays active
    /// with a billing issue, and its expiry is the grace period's end. Once
    /// that passes, a billing issue with no cancellation is Apple's billing
    /// retry. A tester's lifetime access is an active subscription that
    /// never expires: the contract has no lifetime status.
    static func state(_ entitlement: EntitlementFacts?, checkedAt: Date) -> SubscriptionState {
        guard let entitlement else { return SubscriptionState(status: .none, checkedAt: checkedAt) }
        let expiresAt = entitlement.expiresAt
        let billingIssue = entitlement.billingIssueDetectedAt != nil
        if entitlement.isActive {
            if billingIssue {
                return SubscriptionState(status: .gracePeriod, expiresAt: expiresAt,
                                         gracePeriodEndsAt: expiresAt, checkedAt: checkedAt)
            }
            return SubscriptionState(status: entitlement.isTrial ? .trial : .active,
                                     expiresAt: expiresAt, checkedAt: checkedAt)
        }
        if billingIssue, entitlement.unsubscribeDetectedAt == nil {
            return SubscriptionState(status: .billingRetry, expiresAt: expiresAt,
                                     gracePeriodEndsAt: expiresAt, checkedAt: checkedAt)
        }
        return SubscriptionState(status: .expired, expiresAt: expiresAt, checkedAt: checkedAt)
    }

    /// From StoreKit's statuses for the group: the best standing wins, then
    /// the latest expiry. None at all is never subscribed.
    static func state(_ renewals: [RenewalFacts], checkedAt: Date) -> SubscriptionState {
        let best = renewals.max { lhs, rhs in
            if lhs.standing != rhs.standing { return lhs.standing < rhs.standing }
            return (lhs.expiresAt ?? .distantPast) < (rhs.expiresAt ?? .distantPast)
        }
        guard let best else { return SubscriptionState(status: .none, checkedAt: checkedAt) }
        switch best.standing {
        case .subscribed:
            return SubscriptionState(status: best.isFreeTrial ? .trial : .active,
                                     expiresAt: best.expiresAt, checkedAt: checkedAt)
        case .gracePeriod:
            return SubscriptionState(status: .gracePeriod, expiresAt: best.expiresAt,
                                     gracePeriodEndsAt: best.gracePeriodEndsAt ?? best.expiresAt,
                                     checkedAt: checkedAt)
        case .billingRetry:
            return SubscriptionState(status: .billingRetry, expiresAt: best.expiresAt,
                                     gracePeriodEndsAt: best.gracePeriodEndsAt ?? best.expiresAt,
                                     checkedAt: checkedAt)
        case .expired, .revoked:
            return SubscriptionState(status: .expired, expiresAt: best.expiresAt, checkedAt: checkedAt)
        }
    }
}

/// Hands each listener its own stream of states.
@MainActor
final class StateBroadcast {
    private var listeners: [UUID: AsyncStream<SubscriptionState>.Continuation] = [:]

    func stream() -> AsyncStream<SubscriptionState> {
        let (stream, continuation) = AsyncStream<SubscriptionState>.makeStream()
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        return stream
    }

    func send(_ state: SubscriptionState) {
        for listener in listeners.values { listener.yield(state) }
    }
}

// MARK: - RevenueCat

/// Plans, purchases and the state through RevenueCat. Configured once, by
/// `Subscriptions.start()`.
@MainActor
final class RevenueCatBackend: PurchaseBackend {
    /// The entitlement and the offering set up in RevenueCat (#51).
    static let entitlement = "shipped"

    private(set) var loadedOffers: [PlanOffer]?
    private var packages: [Plan: Package] = [:]

    init(apiKey: String) {
        Purchases.logLevel = .warn
        Purchases.configure(withAPIKey: apiKey)
    }

    func offers() async throws -> [PlanOffer] {
        let offerings = try await Purchases.shared.offerings()
        guard let offering = offerings.current else { throw PurchaseError.noPlans }
        let products = offering.availablePackages.map(\.storeProduct)
        let eligibility = await Purchases.shared.checkTrialOrIntroDiscountEligibility(
            productIdentifiers: products.map(\.productIdentifier)
        )
        var offers: [PlanOffer] = []
        var packages: [Plan: Package] = [:]
        for package in offering.availablePackages {
            let product = package.storeProduct
            guard let plan = Plan(productID: product.productIdentifier),
                  let period = product.subscriptionPeriod.map(Self.period) else { continue }
            var trial: PlanPeriod?
            // Only a trial known to be this user's: an unknown answer must
            // not promise nothing to pay today.
            if let intro = product.introductoryDiscount, intro.paymentMode == .freeTrial,
               eligibility[product.productIdentifier]?.status == .eligible {
                trial = Self.period(intro.subscriptionPeriod)
            }
            offers.append(PlanOffer(plan: plan, price: product.localizedPriceString, period: period, trial: trial))
            packages[plan] = package
        }
        guard !offers.isEmpty else { throw PurchaseError.noPlans }
        let sorted = offers.sorted { $0.plan.order < $1.plan.order }
        self.packages = packages
        loadedOffers = sorted
        return sorted
    }

    func purchase(_ plan: Plan) async throws -> PurchaseOutcome {
        if packages[plan] == nil { _ = try await offers() }
        guard let package = packages[plan] else { throw PurchaseError.noPlans }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled { return .cancelled }
            return .purchased(Self.state(result.customerInfo, checkedAt: Date()))
        } catch {
            switch error as? RevenueCat.ErrorCode {
            case .paymentPendingError: return .pending
            case .purchaseCancelledError: return .cancelled
            default: throw error
            }
        }
    }

    func restore() async throws -> SubscriptionState {
        do {
            let info = try await Purchases.shared.restorePurchases()
            return Self.state(info, checkedAt: Date())
        } catch let error where (error as? RevenueCat.ErrorCode) == .purchaseCancelledError {
            throw PurchaseError.cancelled
        }
    }

    func currentState() async throws -> SubscriptionState {
        let asked = Date()
        return Self.state(try await Purchases.shared.customerInfo(), checkedAt: asked)
    }

    func stateChanges() -> AsyncStream<SubscriptionState> {
        let (stream, continuation) = AsyncStream<SubscriptionState>.makeStream()
        let task = Task { @MainActor in
            for await info in Purchases.shared.customerInfoStream {
                continuation.yield(Self.state(info, checkedAt: Date()))
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    static func state(_ info: CustomerInfo, checkedAt: Date) -> SubscriptionState {
        let facts = info.entitlements.all[entitlement].map { entitlement in
            EntitlementFacts(
                isActive: entitlement.isActive,
                isTrial: entitlement.periodType == .trial,
                expiresAt: entitlement.expirationDate,
                billingIssueDetectedAt: entitlement.billingIssueDetectedAt,
                unsubscribeDetectedAt: entitlement.unsubscribeDetectedAt
            )
        }
        return SubscriptionMapping.state(facts, checkedAt: checkedAt)
    }

    private static func period(_ period: RevenueCat.SubscriptionPeriod) -> PlanPeriod {
        let unit: PlanPeriod.Unit
        switch period.unit {
        case .day: unit = .day
        case .week: unit = .week
        case .month: unit = .month
        case .year: unit = .year
        @unknown default: unit = .month
        }
        return PlanPeriod(value: period.value, unit: unit)
    }
}

// MARK: - StoreKit directly

/// Plans, purchases and the state from StoreKit 2 alone: in a build with no
/// RevenueCat key, and in UI tests (`-storeKit`), which buy against the
/// scheme's StoreKit test file.
@MainActor
final class StoreKitBackend: PurchaseBackend {
    private(set) var loadedOffers: [PlanOffer]?
    private var products: [Plan: StoreKit.Product] = [:]
    private let broadcast = StateBroadcast()

    init() {
        // Renewals, refunds and approved Ask to Buy purchases arrive here.
        Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                guard let self, let state = try? await self.currentState() else { continue }
                self.broadcast.send(state)
            }
        }
    }

    func offers() async throws -> [PlanOffer] {
        let products = try await loadProducts()
        // Both plans share a group, and eligibility is the group's.
        let eligible = await products.values.first?.subscription?.isEligibleForIntroOffer ?? false
        var offers: [PlanOffer] = []
        for (plan, product) in products {
            guard let subscription = product.subscription else { continue }
            var trial: PlanPeriod?
            if eligible, let intro = subscription.introductoryOffer, intro.paymentMode == .freeTrial {
                trial = Self.period(intro.period)
            }
            offers.append(PlanOffer(plan: plan, price: product.displayPrice,
                                    period: Self.period(subscription.subscriptionPeriod), trial: trial))
        }
        guard !offers.isEmpty else { throw PurchaseError.noPlans }
        let sorted = offers.sorted { $0.plan.order < $1.plan.order }
        loadedOffers = sorted
        return sorted
    }

    func purchase(_ plan: Plan) async throws -> PurchaseOutcome {
        guard let product = try await loadProducts()[plan] else { throw PurchaseError.noPlans }
        let result: StoreKit.Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch let error where Self.isCancel(error) {
            return .cancelled
        }
        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else { throw PurchaseError.unverified }
            await transaction.finish()
            let answered = Date()
            // The purchase went through even if the status can't be read
            // now: the transaction says enough.
            if let state = try? await state(checkedAt: answered) { return .purchased(state) }
            let isFreeTrial = transaction.offer?.type == .introductory && transaction.offer?.paymentMode == .freeTrial
            return .purchased(SubscriptionState(status: isFreeTrial ? .trial : .active,
                                                expiresAt: transaction.expirationDate, checkedAt: answered))
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .cancelled
        }
    }

    func restore() async throws -> SubscriptionState {
        do {
            try await AppStore.sync()
        } catch let error where Self.isCancel(error) {
            throw PurchaseError.cancelled
        }
        return try await state(checkedAt: Date())
    }

    func currentState() async throws -> SubscriptionState {
        try await state(checkedAt: Date())
    }

    func stateChanges() -> AsyncStream<SubscriptionState> {
        broadcast.stream()
    }

    private func loadProducts() async throws -> [Plan: StoreKit.Product] {
        if !products.isEmpty { return products }
        let found = try await StoreKit.Product.products(for: Plan.allCases.map(\.productID))
        var products: [Plan: StoreKit.Product] = [:]
        for product in found {
            if let plan = Plan(productID: product.id) { products[plan] = product }
        }
        guard !products.isEmpty else { throw PurchaseError.noPlans }
        self.products = products
        return products
    }

    private func state(checkedAt: Date) async throws -> SubscriptionState {
        guard let group = try await loadProducts().values.lazy.compactMap({ $0.subscription?.subscriptionGroupID }).first else {
            throw PurchaseError.noPlans
        }
        let statuses = try await StoreKit.Product.SubscriptionInfo.status(for: group)
        let renewals = statuses.compactMap(Self.facts)
        // Statuses that don't verify can't say the subscription ended.
        if renewals.isEmpty, !statuses.isEmpty { throw PurchaseError.unverified }
        return SubscriptionMapping.state(renewals, checkedAt: checkedAt)
    }

    private static func facts(_ status: StoreKit.Product.SubscriptionInfo.Status) -> RenewalFacts? {
        guard case .verified(let transaction) = status.transaction else { return nil }
        let renewal: StoreKit.Product.SubscriptionInfo.RenewalInfo?
        if case .verified(let info) = status.renewalInfo { renewal = info } else { renewal = nil }
        let standing: RenewalFacts.Standing
        switch status.state {
        case .subscribed: standing = .subscribed
        case .inGracePeriod: standing = .gracePeriod
        case .inBillingRetryPeriod: standing = .billingRetry
        case .revoked: standing = .revoked
        default: standing = .expired
        }
        let isFreeTrial = transaction.offer?.type == .introductory && transaction.offer?.paymentMode == .freeTrial
        return RenewalFacts(standing: standing, expiresAt: transaction.revocationDate ?? transaction.expirationDate,
                            gracePeriodEndsAt: renewal?.gracePeriodExpirationDate, isFreeTrial: isFreeTrial)
    }

    /// The user said no. StoreKit 2 says so as `userCancelled`, and a
    /// StoreKit test session's cancelled payment arrives as the older
    /// `SKError.paymentCancelled`.
    private static func isCancel(_ error: Error) -> Bool {
        if case StoreKit.StoreKitError.userCancelled = error { return true }
        return (error as? SKError)?.code == .paymentCancelled
    }

    private static func period(_ period: StoreKit.Product.SubscriptionPeriod) -> PlanPeriod {
        let unit: PlanPeriod.Unit
        switch period.unit {
        case .day: unit = .day
        case .week: unit = .week
        case .month: unit = .month
        case .year: unit = .year
        @unknown default: unit = .month
        }
        return PlanPeriod(value: period.value, unit: unit)
    }
}

extension Plan {
    /// Yearly first, as the paywall lists them.
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
