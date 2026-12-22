// PaywallModel.swift
import Foundation
import Observation
import SharedKit

/// What the paywall shows and does: the plans, the one selected, buying and
/// restoring, and whether to ask permission for the trial reminder after.
/// The subscription service schedules the reminder itself. The screen acts
/// on what each action returns.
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
    /// Reads whether iOS was asked, and asks it for the trial's reminder.
    @ObservationIgnored let notifications: NotificationService
    @ObservationIgnored private let record: @MainActor (SubscriptionState) -> Void
    /// Tells the service notifications may be allowed now, so the trial's
    /// reminder can be scheduled. The service also tries whenever the app
    /// becomes active, which the permission alert closing may cause, but
    /// not surely after iOS has taken the answer.
    @ObservationIgnored private let remind: @MainActor () async -> Void
    @ObservationIgnored private let clock: () -> Date
    /// The plan a purchase waiting for approval is for. The wait outlasts
    /// the message: a restore or another plan's purchase may come between.
    private(set) var pendingPlan: Plan?
    /// Purchases and restores ended so far: each lets pass any state the
    /// store reports while it runs (`stateChanged`).
    private var actionsEnded = 0

    /// What the screen follows a wait for approval by (`followApproval`).
    struct ApprovalWait: Equatable {
        let plan: Plan?
        let actionsEnded: Int
    }

    /// Changes when the wait starts, moves to another plan or ends, and
    /// once each purchase or restore ends: the store won't report again an
    /// approval it reported while one ran, so the screen follows afresh,
    /// reading the state once more.
    var approvalWait: ApprovalWait { ApprovalWait(plan: pendingPlan, actionsEnded: actionsEnded) }

    init(backend: PurchaseBackend,
         notifications: NotificationService,
         record: @escaping @MainActor (SubscriptionState) -> Void,
         remind: @escaping @MainActor () async -> Void,
         clock: @escaping () -> Date = Date.init) {
        self.backend = backend
        self.notifications = notifications
        self.record = record
        self.remind = remind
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
        defer { endAction() }
        message = nil
        do {
            switch try await backend.purchase(offer.plan) {
            case .purchased(let state):
                pendingPlan = nil
                record(state)
                return await purchased(state, choice: choice)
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

    /// While a purchase waits for approval, goes on once the store reports
    /// it approved: listens first, then reads the state once, so an
    /// approval between the two isn't missed. `.stay` if the wait ends or
    /// the store stops reporting first. The screen runs it again each time
    /// `approvalWait` changes, since a state reported while a purchase or
    /// restore ran was let pass. `choice` is read as each state arrives.
    func followApproval(choice: @MainActor () -> NotificationChoice) async -> Next {
        guard pendingPlan != nil else { return .stay }
        let changes = backend.stateChanges()
        func approved(_ state: SubscriptionState) async -> Next? {
            let next = await stateChanged(state, choice: choice())
            return next == .stay ? nil : next
        }
        if let state = try? await backend.currentState(), let next = await approved(state) { return next }
        for await state in changes {
            if let next = await approved(state) { return next }
        }
        return .stay
    }

    /// While a purchase waits for approval, the store reported `state`:
    /// once it works, the purchase went through.
    func stateChanged(_ state: SubscriptionState, choice: NotificationChoice) async -> Next {
        guard !isBusy, pendingPlan != nil, state.works(at: clock()) else { return .stay }
        pendingPlan = nil
        if message == .pending { message = nil }
        return await purchased(state, choice: choice)
    }

    /// Restores a subscription bought before. Done if one works; otherwise
    /// says there's nothing to restore.
    ///
    /// One that works also ends any wait for approval, before the buttons
    /// are free again: the store may report the restored state as a change
    /// afterwards (RevenueCat's stream does), and `stateChanged` must not
    /// take it for the approval and ask permission for the reminder after
    /// the step is done. A restore that finds nothing keeps the
    /// wait, and the state it found can't pass for an approval.
    func restore() async -> Next {
        guard !isBusy else { return .stay }
        isBusy = true
        defer { endAction() }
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

    /// "Allow notifications" on the reminder's step: asks iOS, which leaves
    /// the user's choice as it is, Never included, and if iOS allows them,
    /// has the subscription service schedule the reminder. Whatever iOS
    /// answers the step is done.
    func allowReminder() async -> Next {
        if await notifications.askForTrialReminder() { await remind() }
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

    /// The buttons are free again, and the screen follows any wait afresh.
    private func endAction() {
        isBusy = false
        actionsEnded += 1
    }

    /// After a purchase: on a free trial, the user who chose Never is asked
    /// to allow the trial's reminder once, unless iOS was asked before.
    /// Anything else is done. The service schedules the reminder.
    private func purchased(_ state: SubscriptionState, choice: NotificationChoice) async -> Next {
        guard state.status == .trial else { return .finish }
        if choice == .never, await notifications.permission() == .notAsked {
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
    static func current(
        _ app: AppModel,
        record: @escaping @MainActor (SubscriptionState) -> Void = { Subscriptions.shared.record($0) }
    ) -> PaywallModel {
        PaywallModel(backend: currentBackend(), notifications: NotificationService(model: app), record: record,
                     remind: { await Subscriptions.shared.updateReminder().value })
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
