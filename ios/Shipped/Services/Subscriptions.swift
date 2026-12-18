// Subscriptions.swift
// The subscription (#52): what the plans cost, buying and restoring them,
// and keeping the state in the shared store, where the lock and the
// extensions read it. RevenueCat runs here, in the main app only.
import Foundation
import Observation
import RevenueCat
import SharedKit
import StoreKit
import UIKit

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

/// The plan the user's subscription is on, for Settings and the
/// Subscription page. Not in the contract's `SubscriptionState`: the app
/// reads it from the store's backend each launch.
enum CurrentPlan: Equatable, Sendable {
    case yearly
    case monthly
    /// Access that never ends and isn't one of the plans, as testers get
    /// from a promotional grant.
    case lifetime

    init(_ plan: Plan) {
        switch plan {
        case .yearly: self = .yearly
        case .monthly: self = .monthly
        }
    }
}

/// One answer from the store's backend: the state, and the plan it is on
/// (nil for none, or one the backend can't tell).
struct SubscriptionReading: Equatable, Sendable {
    var state: SubscriptionState
    var plan: CurrentPlan?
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
    /// `currentState()` with the plan it is on.
    func currentReading() async throws -> SubscriptionReading
    /// `stateChanges()` with the plan each state is on.
    func readingChanges() -> AsyncStream<SubscriptionReading>
}

extension PurchaseBackend {
    /// A backend that can't tell the plan reports none.
    func currentReading() async throws -> SubscriptionReading {
        SubscriptionReading(state: try await currentState(), plan: nil)
    }

    func readingChanges() -> AsyncStream<SubscriptionReading> {
        stateChanges().mapped { SubscriptionReading(state: $0, plan: nil) }
    }
}

/// The subscription service the app runs once, at launch. It reads the
/// state from the store's backend, follows its changes, and keeps it in the
/// shared store: on every change it writes it, then decides the lock.
/// Extensions read the store, never RevenueCat. It also keeps the plan the
/// subscription is on, in memory, for screens (`AppModel.plan`), and the
/// trial reminder in step with the trial, however the trial got here.
@MainActor
@Observable
final class Subscriptions {
    static let shared = Subscriptions()

    /// The plan of the newest answer read; nil before the first answer,
    /// when there's no plan, and in previews, tests and launches on
    /// fixtures.
    private(set) var plan: CurrentPlan?

    /// Set once `start` has run; nil in previews, tests and launches on
    /// fixtures, which then write nothing.
    @ObservationIgnored private(set) var backend: PurchaseBackend?
    private let open: () throws -> SharedStore
    private let reminder: TrialReminder
    private let clock: () -> Date
    /// When the newest state recorded was read. A slower answer to an older
    /// question (the launch read, finishing after a purchase) must not undo
    /// a newer one. A read is stamped when it was asked; a purchase or a
    /// restore when the App Store answered, since its sheet can stay up.
    @ObservationIgnored private var newestAsked: Date?
    /// The same, for the plan. Only readings carry it, and the paywall's
    /// state from a purchase can be stamped after the reading that brings
    /// its plan, so the plan keeps its own stamp.
    @ObservationIgnored private var newestPlanAsked: Date?
    /// Whether a state was recorded this launch. Until one is, nothing is
    /// known of the trial, and the reminder is left as it is.
    @ObservationIgnored private var hasRecorded = false
    /// When the trial the newest state recorded is on ends; nil when that
    /// state isn't a trial, or doesn't say.
    @ObservationIgnored private var trialEndsAt: Date?
    /// The reminder this launch scheduled, so a refresh of the same trial
    /// doesn't schedule it again.
    @ObservationIgnored private var reminded: ScheduledReminder?
    /// The reminder's latest update. Each one waits for the one before, so
    /// a cancel can't land before a schedule that was already under way.
    @ObservationIgnored private var reminderWork: Task<Void, Never>?
    @ObservationIgnored private var becameActive: NSObjectProtocol?

    private struct ScheduledReminder: Equatable {
        var trialEndsAt: Date
        var plan: CurrentPlan?
    }

    init(open: @escaping () throws -> SharedStore = { try SharedStore.open() },
         reminder: TrialReminder = .current,
         clock: @escaping () -> Date = Date.init) {
        self.open = open
        self.reminder = reminder
        self.clock = clock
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
        // Notifications allowed since (on the paywall's step, in Settings)
        // let a trial's reminder be scheduled.
        becameActive = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.updateReminder() }
        }
        // Listening first, so a change during the first read isn't lost.
        let changes = backend.readingChanges()
        Task { [weak self] in
            // Offline, the store keeps the last state read, and the plan
            // stays unknown.
            if let reading = try? await backend.currentReading() { self?.record(reading) }
            for await reading in changes {
                self?.record(reading)
            }
        }
    }

    /// Keeps the reading's plan, unless a newer reading's is kept, then its
    /// state as `record(_:)` of a state does. Returns whether it wrote the
    /// state.
    @discardableResult
    func record(_ reading: SubscriptionReading) -> Bool {
        guard backend != nil else { return false }
        let asked = reading.state.checkedAt
        if newestPlanAsked.map({ asked >= $0 }) ?? true {
            newestPlanAsked = asked
            if plan != reading.plan { plan = reading.plan }
        }
        return record(reading.state)
    }

    /// Keeps `state` in the shared store if its standing changed, then
    /// decides the lock, and brings the trial reminder in step: scheduled
    /// for a trial, dropped once there's none. Does nothing before `start`.
    /// Returns whether it wrote.
    @discardableResult
    func record(_ state: SubscriptionState) -> Bool {
        guard backend != nil else { return false }
        if let newestAsked, state.checkedAt < newestAsked { return false }
        newestAsked = state.checkedAt
        let changed: Bool
        do {
            let store = try open()
            changed = try store.update(.subscription) { current -> Bool in
                if let current, current.hasSameStanding(as: state) { return false }
                current = state
                return true
            }
            if changed { _ = try? LockEnforcer.run(.settingsChanged, store: store) }
        } catch {
            // The next launch or change reads it again.
            return false
        }
        hasRecorded = true
        trialEndsAt = state.status == .trial ? state.expiresAt : nil
        // A state that isn't a trial matters only when it's new: the
        // reminder, maybe from an earlier launch, goes.
        if trialEndsAt != nil || changed { updateReminder() }
        return changed
    }

    /// Brings the trial reminder in step with the newest state recorded,
    /// after any update already under way. A trial gets its reminder once
    /// notifications are allowed, never asking for them; one that ended
    /// or converted loses it. The paywall calls this after its permission
    /// step.
    @discardableResult
    func updateReminder() -> Task<Void, Never> {
        let previous = reminderWork
        let work = Task { [weak self] in
            await previous?.value
            await self?.followTrial()
        }
        reminderWork = work
        return work
    }

    private func followTrial() async {
        // Offline at launch nothing may be recorded: that's no reason to
        // drop a reminder an earlier launch scheduled.
        guard let backend, hasRecorded else { return }
        guard let endsAt = trialEndsAt else {
            reminder.cancel()
            reminded = nil
            return
        }
        // The plan names the price, and may arrive after the trial (the
        // paywall records a purchase's state without one).
        let wanted = ScheduledReminder(trialEndsAt: endsAt, plan: plan)
        guard reminded != wanted, await reminder.permission() == .allowed else { return }
        var offer: PlanOffer?
        if let plan = wanted.plan.flatMap({ Plan($0) }) {
            var offers = backend.loadedOffers
            if offers == nil { offers = try? await backend.offers() }
            offer = offers?.first { $0.plan == plan }
        }
        await reminder.schedule(trialEndsAt: endsAt, offer: offer, now: clock())
        reminded = wanted
    }
}

extension Plan {
    /// The plan a subscription is on, if it's one of these.
    init?(_ plan: CurrentPlan) {
        switch plan {
        case .yearly: self = .yearly
        case .monthly: self = .monthly
        case .lifetime: return nil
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
    /// The product that grants it: a plan's, or a promotional grant's.
    var productID: String?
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
    /// The subscription's product now: after a change of plan, the new
    /// one once it has taken effect.
    var productID: String?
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
        guard let best = best(renewals) else { return SubscriptionState(status: .none, checkedAt: checkedAt) }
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

    /// The plan of RevenueCat's entitlement, whatever its state: its
    /// product's, or lifetime access for an active entitlement that never
    /// expires from a product that isn't a plan. Nil if there's none.
    static func plan(_ entitlement: EntitlementFacts?) -> CurrentPlan? {
        guard let entitlement else { return nil }
        if let plan = entitlement.productID.flatMap(Plan.init(productID:)) { return CurrentPlan(plan) }
        return entitlement.isActive && entitlement.expiresAt == nil ? .lifetime : nil
    }

    /// The plan of the subscription `state(_:checkedAt:)` reads from
    /// StoreKit's statuses, whatever its state. Nil if there's none.
    static func plan(_ renewals: [RenewalFacts]) -> CurrentPlan? {
        best(renewals)?.productID.flatMap(Plan.init(productID:)).map(CurrentPlan.init)
    }

    private static func best(_ renewals: [RenewalFacts]) -> RenewalFacts? {
        renewals.max { lhs, rhs in
            if lhs.standing != rhs.standing { return lhs.standing < rhs.standing }
            return (lhs.expiresAt ?? .distantPast) < (rhs.expiresAt ?? .distantPast)
        }
    }
}

/// Hands each listener its own stream of values.
@MainActor
final class Broadcast<Element: Sendable> {
    private var listeners: [UUID: AsyncStream<Element>.Continuation] = [:]

    func stream() -> AsyncStream<Element> {
        let (stream, continuation) = AsyncStream<Element>.makeStream()
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        return stream
    }

    func send(_ value: Element) {
        for listener in listeners.values { listener.yield(value) }
    }
}

extension AsyncStream where Element: Sendable {
    /// This stream's elements as `transform` makes them, until it ends or
    /// the new stream is dropped.
    func mapped<T: Sendable>(_ transform: @escaping @Sendable (Element) -> T) -> AsyncStream<T> {
        let (stream, continuation) = AsyncStream<T>.makeStream()
        let task = Task {
            for await element in self { continuation.yield(transform(element)) }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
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
            return .purchased(Self.reading(result.customerInfo, checkedAt: Date()).state)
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
            return Self.reading(info, checkedAt: Date()).state
        } catch let error where (error as? RevenueCat.ErrorCode) == .purchaseCancelledError {
            throw PurchaseError.cancelled
        }
    }

    func currentState() async throws -> SubscriptionState {
        try await currentReading().state
    }

    func stateChanges() -> AsyncStream<SubscriptionState> {
        readingChanges().mapped { $0.state }
    }

    func currentReading() async throws -> SubscriptionReading {
        let asked = Date()
        return Self.reading(try await Purchases.shared.customerInfo(), checkedAt: asked)
    }

    func readingChanges() -> AsyncStream<SubscriptionReading> {
        let (stream, continuation) = AsyncStream<SubscriptionReading>.makeStream()
        let task = Task { @MainActor in
            for await info in Purchases.shared.customerInfoStream {
                continuation.yield(Self.reading(info, checkedAt: Date()))
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    static func reading(_ info: CustomerInfo, checkedAt: Date) -> SubscriptionReading {
        let facts = info.entitlements.all[entitlement].map { entitlement in
            EntitlementFacts(
                isActive: entitlement.isActive,
                isTrial: entitlement.periodType == .trial,
                expiresAt: entitlement.expirationDate,
                billingIssueDetectedAt: entitlement.billingIssueDetectedAt,
                unsubscribeDetectedAt: entitlement.unsubscribeDetectedAt,
                productID: entitlement.productIdentifier
            )
        }
        return SubscriptionReading(state: SubscriptionMapping.state(facts, checkedAt: checkedAt),
                                   plan: SubscriptionMapping.plan(facts))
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
    /// Changes from outside the app, for every listener.
    private let updates = Broadcast<SubscriptionState>()
    /// Those changes, and this backend's purchases and restores, with
    /// their plans, for the service. The paywall acts on its own purchases
    /// and restores, and must not take them for an approval.
    private let readings = Broadcast<SubscriptionReading>()

    init() {
        // Renewals, refunds and approved Ask to Buy purchases arrive here.
        Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                guard let self, let reading = try? await self.currentReading() else { continue }
                self.updates.send(reading.state)
                self.readings.send(reading)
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
            let isFreeTrial = transaction.offer?.type == .introductory && transaction.offer?.paymentMode == .freeTrial
            let bought = (try? await reading(checkedAt: answered)) ?? SubscriptionReading(
                state: SubscriptionState(status: isFreeTrial ? .trial : .active,
                                         expiresAt: transaction.expirationDate, checkedAt: answered),
                plan: Plan(productID: transaction.productID).map(CurrentPlan.init)
            )
            // The paywall records the state alone; the service gets its plan.
            readings.send(bought)
            return .purchased(bought.state)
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
        let restored = try await reading(checkedAt: Date())
        readings.send(restored)
        return restored.state
    }

    func currentState() async throws -> SubscriptionState {
        try await currentReading().state
    }

    func stateChanges() -> AsyncStream<SubscriptionState> {
        updates.stream()
    }

    func currentReading() async throws -> SubscriptionReading {
        try await reading(checkedAt: Date())
    }

    func readingChanges() -> AsyncStream<SubscriptionReading> {
        readings.stream()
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

    private func reading(checkedAt: Date) async throws -> SubscriptionReading {
        guard let group = try await loadProducts().values.lazy.compactMap({ $0.subscription?.subscriptionGroupID }).first else {
            throw PurchaseError.noPlans
        }
        let statuses = try await StoreKit.Product.SubscriptionInfo.status(for: group)
        let renewals = statuses.compactMap(Self.facts)
        // Statuses that don't verify can't say the subscription ended.
        if renewals.isEmpty, !statuses.isEmpty { throw PurchaseError.unverified }
        return SubscriptionReading(state: SubscriptionMapping.state(renewals, checkedAt: checkedAt),
                                   plan: SubscriptionMapping.plan(renewals))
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
                            gracePeriodEndsAt: renewal?.gracePeriodExpirationDate, isFreeTrial: isFreeTrial,
                            productID: transaction.productID)
    }

    /// The user said no, which StoreKit 2 throws as `userCancelled`.
    private static func isCancel(_ error: Error) -> Bool {
        if case StoreKit.StoreKitError.userCancelled = error { return true }
        return false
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
