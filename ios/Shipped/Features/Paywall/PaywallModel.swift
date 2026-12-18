// PaywallModel.swift
import Foundation
import Observation
import SharedKit

/// What the paywall shows and does: the plans, the one selected, buying and
/// restoring, and whether to ask for the trial reminder after. The screen
/// acts on what each action returns.
@MainActor
@Observable
final class PaywallModel {
    enum Loading: Equatable {
        case loading
        case failed
        case ready
    }

    /// A line under the plans after something didn't go through.
    enum Message: Equatable {
        /// Waiting for approval (Ask to Buy); it goes on by itself once
        /// approved.
        case pending
        case purchaseFailed
        case nothingToRestore
        case restoreFailed
    }

    /// What the screen does next.
    enum Next: Equatable {
        case stay
        /// The step is done.
        case finish
        /// Ask for permission to show the trial reminder (board 12c).
        case askForReminder
    }

    private(set) var offers: [PlanOffer]
    /// The last load failed; shown only while there are no plans.
    private var loadFailed = false
    var selected: Plan = .yearly
    /// A purchase or restore is running; the buttons wait.
    private(set) var isBusy = false
    private(set) var message: Message?
    /// Whether the trial reminder's permission step shows.
    private(set) var isAskingForReminder = false

    @ObservationIgnored let backend: PurchaseBackend
    @ObservationIgnored private let reminder: TrialReminder
    @ObservationIgnored private let record: @MainActor (SubscriptionState) -> Void
    @ObservationIgnored private let clock: () -> Date
    /// The plan a purchase waiting for approval is for. The wait outlasts
    /// the message: a restore or another plan's purchase may come between.
    private(set) var pendingPlan: Plan?

    init(backend: PurchaseBackend,
         reminder: TrialReminder,
         record: @escaping @MainActor (SubscriptionState) -> Void,
         clock: @escaping () -> Date = Date.init) {
        self.backend = backend
        self.reminder = reminder
        self.record = record
        self.clock = clock
        offers = backend.loadedOffers ?? []
    }

    var loading: Loading {
        if !offers.isEmpty { return .ready }
        return loadFailed ? .failed : .loading
    }

    /// The selected plan's offer, or the first one if it isn't sold.
    var selectedOffer: PlanOffer? {
        offers.first { $0.plan == selected } ?? offers.first
    }

    /// Loads the plans. A failure keeps plans already shown.
    func load() async {
        loadFailed = false
        do {
            offers = try await backend.offers()
        } catch {
            loadFailed = true
        }
    }

    func select(_ plan: Plan) {
        guard !isBusy else { return }
        selected = plan
        if message != .pending { message = nil }
    }

    /// Buys the selected plan. `choice` is how often the user wants to be
    /// notified, which decides whether to ask for the reminder.
    func subscribe(choice: NotificationChoice) async -> Next {
        guard !isBusy, let offer = selectedOffer else { return .stay }
        isBusy = true
        defer { isBusy = false }
        message = nil
        do {
            switch try await backend.purchase(offer.plan) {
            case .purchased(let state):
                pendingPlan = nil
                record(state)
                return await purchased(state, offer: offer, choice: choice)
            case .cancelled:
                return .stay
            case .pending:
                pendingPlan = offer.plan
                message = .pending
                return .stay
            }
        } catch {
            message = .purchaseFailed
            return .stay
        }
    }

    /// While a purchase waits for approval, the store reported `state`:
    /// once it works, the purchase went through.
    func stateChanged(_ state: SubscriptionState, choice: NotificationChoice) async -> Next {
        guard !isBusy, let plan = pendingPlan, state.works(at: clock()),
              let offer = offers.first(where: { $0.plan == plan }) else { return .stay }
        pendingPlan = nil
        if message == .pending { message = nil }
        return await purchased(state, offer: offer, choice: choice)
    }

    /// Restores a subscription bought before. Done if one works; otherwise
    /// says there's nothing to restore.
    ///
    /// One that works also ends any wait for approval, before the buttons
    /// are free again: the store may report the restored state as a change
    /// afterwards (RevenueCat's stream does), and `stateChanged` must not
    /// take it for the approval and schedule a reminder or ask for one
    /// after the step is done. A restore that finds nothing keeps the
    /// wait, and the state it found can't pass for an approval.
    func restore() async -> Next {
        guard !isBusy else { return .stay }
        isBusy = true
        defer { isBusy = false }
        message = nil
        do {
            let state = try await backend.restore()
            record(state)
            if state.works(at: clock()) {
                pendingPlan = nil
                return .finish
            }
            message = .nothingToRestore
        } catch {
            // Cancelling the App Store's sign-in is not a failure.
            if (error as? PurchaseError) != .cancelled { message = .restoreFailed }
        }
        return .stay
    }

    /// "Allow notifications" on the reminder's step: ask iOS, whatever it
    /// answers the step is done.
    func allowReminder() async -> Next {
        _ = await reminder.askPermission()
        isAskingForReminder = false
        return .finish
    }

    /// "Not now" on the reminder's step.
    func skipReminder() -> Next {
        isAskingForReminder = false
        return .finish
    }

    /// Back from the reminder's step shows the paywall again.
    func backFromReminder() {
        isAskingForReminder = false
    }

    /// After a purchase: a free trial gets its reminder, and the user who
    /// chose Never is asked for permission once, unless iOS was asked
    /// before. Anything else is done.
    private func purchased(_ state: SubscriptionState, offer: PlanOffer, choice: NotificationChoice) async -> Next {
        let now = clock()
        guard state.status == .trial, let trial = offer.trial else { return .finish }
        let endsAt = state.expiresAt ?? trial.end(from: now) ?? now
        await reminder.schedule(trialEndsAt: endsAt, offer: offer, now: now)
        if choice == .never, await reminder.permission() == .notAsked {
            isAskingForReminder = true
            return .askForReminder
        }
        return .finish
    }
}

extension PaywallModel {
    /// The model for this launch: the live subscriptions once they have
    /// started, which records each state in the shared store. Previews,
    /// tests and launches on fixtures sell fixed plans instead, or StoreKit
    /// with its test file under `-storeKit`; those record nothing.
    static func current() -> PaywallModel {
        PaywallModel(backend: currentBackend(), reminder: .current,
                     record: { Subscriptions.shared.record($0) })
    }

    private static func currentBackend() -> PurchaseBackend {
        if let live = Subscriptions.shared.backend { return live }
        #if DEBUG
        if RevenueCatKey.usesStoreKitDirectly { return storeKitFallback }
        return FixtureBackend()
        #else
        // `start` runs at every launch of a release build.
        return storeKitFallback
        #endif
    }

    /// One StoreKit backend for when the live one isn't there, so its
    /// listener starts once however often the screen is made.
    private static let storeKitFallback = StoreKitBackend()
}

#if DEBUG
/// Debug builds: the plans at their US prices, bought at once. Previews,
/// render tests and the scene launcher sell these.
@MainActor
final class FixtureBackend: PurchaseBackend {
    static let offers = [
        PlanOffer(plan: .yearly, price: "$29.99", period: PlanPeriod(value: 1, unit: .year),
                  trial: PlanPeriod(value: 1, unit: .week)),
        PlanOffer(plan: .monthly, price: "$4.99", period: PlanPeriod(value: 1, unit: .month), trial: nil),
    ]

    let loadedOffers: [PlanOffer]? = FixtureBackend.offers

    func offers() async throws -> [PlanOffer] { Self.offers }

    func purchase(_ plan: Plan) async throws -> PurchaseOutcome {
        let now = Date()
        let offer = Self.offers.first { $0.plan == plan }
        if let trial = offer?.trial {
            return .purchased(SubscriptionState(status: .trial, expiresAt: trial.end(from: now), checkedAt: now))
        }
        return .purchased(SubscriptionState(status: .active, expiresAt: offer?.period.end(from: now), checkedAt: now))
    }

    func restore() async throws -> SubscriptionState { SubscriptionState(status: .none, checkedAt: Date()) }

    func currentState() async throws -> SubscriptionState { SubscriptionState(status: .none, checkedAt: Date()) }

    func stateChanges() -> AsyncStream<SubscriptionState> { AsyncStream { $0.finish() } }
}
#endif
