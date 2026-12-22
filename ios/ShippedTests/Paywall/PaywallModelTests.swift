// PaywallModelTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// Buying, restoring and the trial reminder's permission step, over a
/// backend and a notification center that stand in for the store and iOS.
/// The paywall never schedules the reminder: the service does, from the
/// state the paywall records.
@MainActor
final class PaywallModelTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_350_531)
    private var backend: FakeBackend!
    private var center: FakeCenter!
    private var recorded: [SubscriptionState] = []
    /// How often the service was told to schedule the reminder.
    private var reminds = 0

    override func setUp() async throws {
        backend = FakeBackend()
        center = FakeCenter()
        recorded = []
        reminds = 0
    }

    private func makeModel() async -> PaywallModel {
        let model = PaywallModel(backend: backend, reminder: center.reminder,
                                 record: { [unowned self] in self.recorded.append($0) },
                                 remind: { [unowned self] in self.reminds += 1 },
                                 clock: { [now] in now })
        await model.load()
        return model
    }

    /// The service the reminder's step asks through, over the center's iOS.
    private func notifications() -> NotificationService {
        NotificationService(model: AppModel(source: FakeStore(.threeOfFive)), system: center.system)
    }

    private var trial: SubscriptionState {
        SubscriptionState(status: .trial, expiresAt: now.addingTimeInterval(7 * 86_400), checkedAt: now)
    }

    func testYearlyIsSelectedAndTheHeadlineFollowsTheSelection() async {
        let model = await makeModel()
        XCTAssertEqual(model.loading, .ready)
        XCTAssertEqual(model.selectedOffer?.plan, .yearly)
        model.select(.monthly)
        XCTAssertEqual(model.selectedOffer?.plan, .monthly)
    }

    func testAYearlyTrialAsksForTheReminderAfterNever() async {
        backend.outcome = .purchased(trial)
        let model = await makeModel()
        let next = await model.subscribe(choice: .never)
        XCTAssertEqual(next, .askForReminder)
        XCTAssertTrue(model.isAskingForReminder)
        XCTAssertEqual(recorded, [trial])
        XCTAssertTrue(center.scheduled.isEmpty, "The service schedules it")

        let allowed = await model.allowReminder(asking: notifications())
        XCTAssertEqual(allowed, .finish)
        XCTAssertEqual(center.system.asks, 1)
        XCTAssertEqual(reminds, 1, "Allowed: the service schedules it now")
        XCTAssertFalse(model.isAskingForReminder)
    }

    func testDecliningOnTheReminderStepStillFinishes() async {
        backend.outcome = .purchased(trial)
        center = FakeCenter(answer: false)
        let model = await makeModel()
        _ = await model.subscribe(choice: .never)
        let next = await model.allowReminder(asking: notifications())
        XCTAssertEqual(next, .finish)
        XCTAssertEqual(center.system.asks, 1)
        XCTAssertEqual(reminds, 0)
    }

    func testNotAskedAgainWhenAllowedDeniedOrAChoiceWasMade() async {
        backend.outcome = .purchased(trial)
        for (permission, choice) in [(TrialReminder.Permission.allowed, NotificationChoice.never),
                                     (.denied, .never), (.notAsked, .bigMoments), (.notAsked, .everyCommit)] {
            center = FakeCenter(permission)
            let model = await makeModel()
            let next = await model.subscribe(choice: choice)
            XCTAssertEqual(next, .finish, "\(permission), \(choice)")
            XCTAssertEqual(center.system.asks, 0, "\(permission), \(choice)")
            XCTAssertTrue(center.scheduled.isEmpty, "\(permission), \(choice)")
        }
        XCTAssertEqual(reminds, 0)
    }

    func testSkippingTheReminderStillFinishes() async {
        backend.outcome = .purchased(trial)
        let model = await makeModel()
        _ = await model.subscribe(choice: .never)
        XCTAssertEqual(model.skipReminder(), .finish)
        XCTAssertEqual(center.system.asks, 0)
    }

    func testBackFromTheReminderShowsThePaywall() async {
        backend.outcome = .purchased(trial)
        let model = await makeModel()
        _ = await model.subscribe(choice: .never)
        model.backFromReminder()
        XCTAssertFalse(model.isAskingForReminder)
    }

    func testMonthlyHasNoReminder() async {
        let active = SubscriptionState(status: .active, expiresAt: now.addingTimeInterval(30 * 86_400), checkedAt: now)
        backend.outcome = .purchased(active)
        let model = await makeModel()
        model.select(.monthly)
        let next = await model.subscribe(choice: .never)
        XCTAssertEqual(next, .finish)
        XCTAssertEqual(backend.bought, [.monthly])
        XCTAssertEqual(recorded, [active])
        XCTAssertTrue(center.scheduled.isEmpty)
    }

    func testCancellingStaysQuietly() async {
        backend.outcome = .cancelled
        let model = await makeModel()
        let next = await model.subscribe(choice: .never)
        XCTAssertEqual(next, .stay)
        XCTAssertNil(model.message)
        XCTAssertTrue(recorded.isEmpty)
        XCTAssertFalse(model.isBusy)
    }

    func testAFailureSaysSo() async {
        backend.failsPurchase = true
        let model = await makeModel()
        let next = await model.subscribe(choice: .never)
        XCTAssertEqual(next, .stay)
        XCTAssertEqual(model.message, .purchaseFailed)
    }

    func testAskToBuyWaitsForApproval() async {
        backend.outcome = .pending
        let model = await makeModel()
        let next = await model.subscribe(choice: .bigMoments)
        XCTAssertEqual(next, .stay)
        XCTAssertEqual(model.message, .pending)
        // Selecting another plan keeps the wait.
        model.select(.monthly)
        XCTAssertEqual(model.message, .pending)

        // A state that doesn't work yet changes nothing; an approved one goes on.
        let none = await model.stateChanged(SubscriptionState(status: .none, checkedAt: now), choice: .bigMoments)
        XCTAssertEqual(none, .stay)
        let approved = await model.stateChanged(trial, choice: .bigMoments)
        XCTAssertEqual(approved, .finish)
        XCTAssertNil(model.message)
        XCTAssertTrue(center.scheduled.isEmpty, "The service schedules the approved trial's reminder")
    }

    func testAnApprovedTrialAsksForTheReminderAfterNever() async {
        backend.outcome = .pending
        let model = await makeModel()
        _ = await model.subscribe(choice: .never)
        let approved = await model.stateChanged(trial, choice: .never)
        XCTAssertEqual(approved, .askForReminder)
        XCTAssertTrue(model.isAskingForReminder)
    }

    func testAnApprovalAfterARestoreThatFoundNothingStillGoesOn() async {
        backend.outcome = .pending
        let model = await makeModel()
        _ = await model.subscribe(choice: .bigMoments)
        _ = await model.restore()
        XCTAssertEqual(model.message, .nothingToRestore)
        XCTAssertEqual(model.pendingPlan, .yearly)

        // The store reports the restored state as a change too; it isn't
        // the approval.
        let restored = await model.stateChanged(backend.restored, choice: .bigMoments)
        XCTAssertEqual(restored, .stay)
        XCTAssertEqual(model.pendingPlan, .yearly)

        let approved = await model.stateChanged(trial, choice: .bigMoments)
        XCTAssertEqual(approved, .finish)
        XCTAssertNil(model.pendingPlan)
    }

    func testARestoreThatFindsASubscriptionIsNotTheApproval() async {
        backend.outcome = .pending
        let model = await makeModel()
        _ = await model.subscribe(choice: .never)
        XCTAssertEqual(model.pendingPlan, .yearly)

        backend.restored = trial
        let next = await model.restore()
        XCTAssertEqual(next, .finish)
        XCTAssertNil(model.pendingPlan, "The restore ends the wait")

        // The store reports the restored state as a change after the
        // restore: nothing follows it.
        let after = await model.stateChanged(trial, choice: .never)
        XCTAssertEqual(after, .stay)
        XCTAssertFalse(model.isAskingForReminder)
        XCTAssertTrue(center.scheduled.isEmpty)
        XCTAssertEqual(center.system.asks, 0)
        XCTAssertEqual(recorded, [trial])
    }

    /// An approval the store reports while a restore that finds nothing,
    /// or another plan's purchase that is cancelled, runs is let pass, and
    /// the store doesn't report it again. Once the action ends the wait
    /// is followed afresh, which reads the approved state and goes on.
    func testAnApprovalReportedWhileBusyGoesOnOnceTheActionEnds() async {
        let actions: [(String, @MainActor (PaywallModel) async -> PaywallModel.Next)] = [
            ("restore", { await $0.restore() }),
            ("another plan's purchase", { model in
                model.select(.monthly)
                return await model.subscribe(choice: .never)
            }),
        ]
        for (name, action) in actions {
            backend = FakeBackend()
            backend.outcome = .pending
            let model = await makeModel()
            _ = await model.subscribe(choice: .never)
            let before = model.approvalWait
            XCTAssertEqual(before.plan, .yearly, name)

            backend.outcome = .cancelled
            backend.during = { [unowned self] in
                // The approval lands while the action runs.
                self.backend.current = self.trial
                let dropped = await model.stateChanged(self.trial, choice: .never)
                XCTAssertEqual(dropped, .stay, name)
            }
            let next = await action(model)
            backend.during = nil
            XCTAssertEqual(next, .stay, name)
            XCTAssertEqual(model.pendingPlan, .yearly, "\(name): the wait is still on")
            XCTAssertNotEqual(model.approvalWait, before, "\(name): the screen follows afresh")

            let approved = await model.followApproval { .never }
            XCTAssertEqual(approved, .askForReminder, name)
            XCTAssertTrue(model.isAskingForReminder, name)
            XCTAssertNil(model.pendingPlan, name)
        }
    }

    func testFollowingTheWaitReadsTheStateThenListens() async {
        backend.outcome = .pending
        let model = await makeModel()
        _ = await model.subscribe(choice: .bigMoments)

        backend.keepsListening = true
        let follow = Task { await model.followApproval { .bigMoments } }
        await backend.listening()
        backend.report(SubscriptionState(status: .none, checkedAt: now))
        backend.report(trial)
        let next = await follow.value
        XCTAssertEqual(next, .finish)
        XCTAssertNil(model.pendingPlan)
    }

    func testFollowingWithoutAWaitDoesNothing() async {
        backend.current = trial
        let model = await makeModel()
        let next = await model.followApproval { .never }
        XCTAssertEqual(next, .stay)
        XCTAssertEqual(backend.listeners, 0)
    }

    func testARestoreThatFindsASubscriptionLeavesNothingToFollow() async {
        backend.outcome = .pending
        let model = await makeModel()
        _ = await model.subscribe(choice: .never)
        backend.restored = trial
        backend.current = trial
        let next = await model.restore()
        XCTAssertEqual(next, .finish)
        XCTAssertNil(model.approvalWait.plan)

        let after = await model.followApproval { .never }
        XCTAssertEqual(after, .stay)
        XCTAssertFalse(model.isAskingForReminder)
        XCTAssertEqual(center.system.asks, 0)
    }

    func testStateChangesWithoutAPendingPurchaseDoNothing() async {
        let model = await makeModel()
        let next = await model.stateChanged(trial, choice: .never)
        XCTAssertEqual(next, .stay)
    }

    func testRestore() async {
        backend.restored = trial
        var model = await makeModel()
        var next = await model.restore()
        XCTAssertEqual(next, .finish)
        XCTAssertEqual(recorded, [trial])

        backend.restored = SubscriptionState(status: .expired, expiresAt: now.addingTimeInterval(-86_400), checkedAt: now)
        model = await makeModel()
        next = await model.restore()
        XCTAssertEqual(next, .stay)
        XCTAssertEqual(model.message, .nothingToRestore)

        backend.restoreError = PurchaseError.cancelled
        model = await makeModel()
        next = await model.restore()
        XCTAssertEqual(next, .stay)
        XCTAssertNil(model.message, "Cancelling the sign-in isn't a failure")

        backend.restoreError = URLError(.notConnectedToInternet)
        next = await model.restore()
        XCTAssertEqual(model.message, .restoreFailed)
    }

    func testPlansThatDontLoadCanBeTriedAgain() async {
        backend.failsOffers = true
        let model = await makeModel()
        XCTAssertEqual(model.loading, .failed)
        XCTAssertNil(model.selectedOffer)
        let next = await model.subscribe(choice: .never)
        XCTAssertEqual(next, .stay)
        XCTAssertTrue(backend.bought.isEmpty)

        backend.failsOffers = false
        await model.load()
        XCTAssertEqual(model.loading, .ready)
    }

    func testPlansLoadedBeforeShowAtOnce() {
        backend.loadedOffers = FakeBackend.offers
        let model = PaywallModel(backend: backend, reminder: center.reminder, record: { _ in }, remind: {})
        XCTAssertEqual(model.loading, .ready)
        XCTAssertEqual(model.offers, FakeBackend.offers)
    }
}

@MainActor
private final class FakeBackend: PurchaseBackend {
    static let offers = [
        PlanOffer(plan: .yearly, price: "$29.99", period: PlanPeriod(value: 1, unit: .year),
                  trial: PlanPeriod(value: 1, unit: .week)),
        PlanOffer(plan: .monthly, price: "$4.99", period: PlanPeriod(value: 1, unit: .month), trial: nil),
    ]

    var loadedOffers: [PlanOffer]?
    var outcome: PurchaseOutcome = .cancelled
    var failsPurchase = false
    var failsOffers = false
    var restored = SubscriptionState(status: .none, checkedAt: .distantPast)
    var restoreError: Error?
    /// What `currentState` reads.
    var current = SubscriptionState(status: .none, checkedAt: .distantPast)
    /// Runs while a purchase or restore waits for the store.
    var during: (@MainActor () async -> Void)?
    private(set) var bought: [Plan] = []
    private(set) var listeners = 0
    private var changes: AsyncStream<SubscriptionState>.Continuation?

    func offers() async throws -> [PlanOffer] {
        if failsOffers { throw URLError(.notConnectedToInternet) }
        return Self.offers
    }

    func purchase(_ plan: Plan) async throws -> PurchaseOutcome {
        bought.append(plan)
        await during?()
        if failsPurchase { throw URLError(.notConnectedToInternet) }
        return outcome
    }

    func restore() async throws -> SubscriptionState {
        await during?()
        if let restoreError { throw restoreError }
        return restored
    }

    func currentState() async throws -> SubscriptionState { current }

    /// A listener that is never told anything ends at once, so a follow
    /// that misses its approval returns rather than waits forever.
    func stateChanges() -> AsyncStream<SubscriptionState> {
        listeners += 1
        let (stream, continuation) = AsyncStream<SubscriptionState>.makeStream()
        if keepsListening { changes = continuation } else { continuation.finish() }
        return stream
    }

    /// Whether listeners stay open for `report`.
    var keepsListening = false

    /// Waits until a listener is open.
    func listening() async {
        for _ in 0..<100 where changes == nil { await Task.yield() }
        XCTAssertNotNil(changes, "Nothing listened")
    }

    func report(_ state: SubscriptionState) {
        changes?.yield(state)
    }
}

/// Stands in for the notification center: what iOS allows, scripted, and
/// what was scheduled.
@MainActor
private final class FakeCenter {
    let system: ScriptedNotificationSystem
    private(set) var scheduled: [(date: Date, body: String)] = []

    init(_ permission: NotificationPermission = .notAsked, answer: Bool = true) {
        system = ScriptedNotificationSystem(permission, answer: answer)
    }

    var reminder: TrialReminder {
        TrialReminder(
            permission: { [system] in await system.permission() },
            add: { [unowned self] date, body in self.scheduled.append((date, body)) },
            cancel: {}
        )
    }
}
