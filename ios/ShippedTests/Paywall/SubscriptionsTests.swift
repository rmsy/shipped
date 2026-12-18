// SubscriptionsTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The subscription service keeps the state in a shared store in a
/// temporary folder: written on each change of standing, never undone by an
/// older answer, and nothing before it starts. It keeps the trial reminder
/// in step with the trial, over a notification center that stands in for
/// iOS's.
@MainActor
final class SubscriptionsTests: XCTestCase {
    private var directory: URL!
    private let t0 = Date(timeIntervalSince1970: 1_797_350_531)
    private var center: ReminderCenter!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SubscriptionsTests-\(UUID().uuidString)", isDirectory: true)
        center = ReminderCenter()
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try super.tearDownWithError()
    }

    private func makeSubscriptions() throws -> (Subscriptions, SharedStore) {
        let store = try SharedStore.open(directory: directory)
        return (Subscriptions(open: { store }, reminder: center.reminder, clock: { [t0] in t0 }), store)
    }

    private func state(_ status: SubscriptionState.Status, at checked: Date, expires: TimeInterval = 7 * 86_400) -> SubscriptionState {
        SubscriptionState(status: status, expiresAt: t0.addingTimeInterval(expires), checkedAt: checked)
    }

    func testNothingIsWrittenBeforeItStarts() throws {
        let (subscriptions, store) = try makeSubscriptions()
        XCTAssertFalse(subscriptions.record(state(.trial, at: t0)))
        XCTAssertNil(try store.read(.subscription))
    }

    func testEachStateIsWrittenForTheExtensions() throws {
        let (subscriptions, store) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        for (index, status) in SubscriptionState.Status.allCases.enumerated() {
            let written = state(status, at: t0.addingTimeInterval(Double(index)))
            subscriptions.record(written)
            XCTAssertEqual(try store.read(.subscription), written, "\(status)")
        }
    }

    func testTheSameStandingIsNotWrittenAgain() throws {
        let (subscriptions, store) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        XCTAssertTrue(subscriptions.record(state(.trial, at: t0)))
        XCTAssertFalse(subscriptions.record(state(.trial, at: t0.addingTimeInterval(60))))
        XCTAssertEqual(try store.read(.subscription)?.checkedAt, t0)
        XCTAssertTrue(subscriptions.record(state(.active, at: t0.addingTimeInterval(120), expires: 365 * 86_400)))
        XCTAssertEqual(try store.read(.subscription)?.status, .active)
    }

    func testAnOlderAnswerDoesNotUndoANewerOne() throws {
        let (subscriptions, store) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        // The purchase's answer first, then the launch's read that was
        // asked before it.
        XCTAssertTrue(subscriptions.record(state(.trial, at: t0.addingTimeInterval(10))))
        XCTAssertFalse(subscriptions.record(SubscriptionState(status: .none, checkedAt: t0)))
        XCTAssertEqual(try store.read(.subscription)?.status, .trial)
    }

    func testTheReminderGoesOnceThereIsNoTrial() async throws {
        // A reminder an earlier launch scheduled; this launch can't
        // schedule one.
        center.pending = (t0.addingTimeInterval(5 * 86_400), "Earlier launch")
        center.permission = .denied
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        subscriptions.record(state(.trial, at: t0))
        await subscriptions.updateReminder().value
        XCTAssertNotNil(center.pending, "The trial keeps it")

        subscriptions.record(state(.active, at: t0.addingTimeInterval(1), expires: 365 * 86_400))
        await subscriptions.updateReminder().value
        XCTAssertNil(center.pending, "Converted: it's gone")
    }

    func testStartingReadsTheStateAndFollowsChanges() async throws {
        let (subscriptions, store) = try makeSubscriptions()
        let backend = IdleBackend()
        backend.current = SubscriptionReading(state: state(.none, at: t0))
        subscriptions.start(with: backend)
        try await waitUntil { try store.read(.subscription)?.status == SubscriptionState.Status.none }

        backend.send(SubscriptionReading(state: state(.trial, at: t0.addingTimeInterval(5))))
        try await waitUntil { try store.read(.subscription)?.status == .trial }
    }

    // MARK: The trial reminder

    private func trial(at checked: Date, plan: CurrentPlan? = .yearly) -> SubscriptionReading {
        SubscriptionReading(state: state(.trial, at: checked), plan: plan)
    }

    func testATrialFromTheStoreGetsItsReminderOnce() async throws {
        let (subscriptions, _) = try makeSubscriptions()
        let backend = IdleBackend()
        subscriptions.start(with: backend)
        // Approved through Ask to Buy after a relaunch, restored, or an
        // offer code redeemed: the store reports it, no paywall involved.
        backend.send(trial(at: t0))
        try await waitUntil { center.scheduled.count == 1 }
        XCTAssertEqual(center.scheduled.first?.date, t0.addingTimeInterval(5 * 86_400))
        XCTAssertEqual(center.scheduled.first?.body, "Your free trial ends in 2 days. Then it’s $29.99 a year.")
        XCTAssertEqual(backend.offersAsked, 1, "The price comes from the store")

        // Refreshes of the same trial don't schedule it again.
        for minutes in 1...3 {
            subscriptions.record(trial(at: t0.addingTimeInterval(Double(minutes) * 60)))
            await subscriptions.updateReminder().value
        }
        XCTAssertEqual(center.scheduled.count, 1)
        XCTAssertEqual(center.asks, 0)
    }

    func testThePaywallsTrialGetsItsPriceOnceThePlanArrives() async throws {
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        // The paywall records the purchase's state, which has no plan.
        subscriptions.record(state(.trial, at: t0))
        await subscriptions.updateReminder().value
        XCTAssertEqual(center.scheduled.map(\.body), ["Your free trial ends in 2 days."])

        subscriptions.record(trial(at: t0.addingTimeInterval(1)))
        await subscriptions.updateReminder().value
        XCTAssertEqual(center.scheduled.map(\.body), ["Your free trial ends in 2 days.",
                                                       "Your free trial ends in 2 days. Then it’s $29.99 a year."])
        XCTAssertEqual(center.pending?.date, t0.addingTimeInterval(5 * 86_400))
    }

    func testANewTrialEndMovesTheReminder() async throws {
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        subscriptions.record(trial(at: t0))
        subscriptions.record(SubscriptionReading(state: state(.trial, at: t0.addingTimeInterval(1), expires: 14 * 86_400),
                                                 plan: .yearly))
        await subscriptions.updateReminder().value
        XCTAssertEqual(center.pending?.date, t0.addingTimeInterval(12 * 86_400))
    }

    func testATrialThatEndsOrConvertsLosesItsReminder() async throws {
        for next in [SubscriptionState.Status.active, .expired, .none] {
            center = ReminderCenter()
            let (subscriptions, _) = try makeSubscriptions()
            subscriptions.start(with: IdleBackend())
            subscriptions.record(trial(at: t0))
            await subscriptions.updateReminder().value
            XCTAssertNotNil(center.pending, "\(next)")

            subscriptions.record(state(next, at: t0.addingTimeInterval(1), expires: 365 * 86_400))
            await subscriptions.updateReminder().value
            XCTAssertNil(center.pending, "\(next)")
        }
    }

    func testACancelWaitsForAScheduleUnderWay() async throws {
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        center.holdsAdds = true
        subscriptions.record(trial(at: t0))
        try await waitUntil { center.heldAdds == 1 }
        // The trial converts while the reminder is still being added.
        subscriptions.record(state(.active, at: t0.addingTimeInterval(1), expires: 365 * 86_400))
        center.releaseAdds()
        await subscriptions.updateReminder().value
        XCTAssertEqual(center.scheduled.count, 1)
        XCTAssertNil(center.pending, "The reminder added last is gone")
    }

    func testNothingIsScheduledOrAskedWithoutPermission() async throws {
        for permission in [TrialReminder.Permission.notAsked, .denied] {
            center = ReminderCenter()
            center.permission = permission
            let (subscriptions, _) = try makeSubscriptions()
            subscriptions.start(with: IdleBackend())
            subscriptions.record(trial(at: t0))
            await subscriptions.updateReminder().value
            XCTAssertTrue(center.scheduled.isEmpty, "\(permission)")
            XCTAssertEqual(center.asks, 0, "\(permission)")

            // Allowed later (the paywall's step, Settings): the next update
            // schedules it.
            center.permission = .allowed
            await subscriptions.updateReminder().value
            XCTAssertEqual(center.scheduled.count, 1, "\(permission)")
        }
    }

    func testAnUpdateBeforeAnyStateKeepsTheReminder() async throws {
        let (subscriptions, _) = try makeSubscriptions()
        // Offline at launch: the first read fails, so nothing is recorded,
        // then the app becomes active.
        subscriptions.start(with: IdleBackend(failsReading: true))
        await subscriptions.updateReminder().value
        XCTAssertEqual(center.cancels, 0)
    }

    func testNoReminderBeforeItStarts() async throws {
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.record(trial(at: t0))
        await subscriptions.updateReminder().value
        XCTAssertTrue(center.scheduled.isEmpty)
    }

    // MARK: The plan

    private func reading(_ plan: CurrentPlan?, at checked: Date) -> SubscriptionReading {
        SubscriptionReading(state: state(.active, at: checked, expires: 365 * 86_400), plan: plan)
    }

    func testNoPlanIsKeptBeforeItStarts() throws {
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.record(reading(.yearly, at: t0))
        XCTAssertNil(subscriptions.plan)
    }

    func testTheNewestReadingsPlanIsKept() throws {
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        subscriptions.record(reading(.monthly, at: t0))
        XCTAssertEqual(subscriptions.plan, .monthly)
        // The same standing on another plan: nothing to write, but the plan
        // changes.
        XCTAssertFalse(subscriptions.record(reading(.yearly, at: t0.addingTimeInterval(10))))
        XCTAssertEqual(subscriptions.plan, .yearly)
        // An older answer doesn't undo it.
        subscriptions.record(reading(.monthly, at: t0.addingTimeInterval(5)))
        XCTAssertEqual(subscriptions.plan, .yearly)
        subscriptions.record(reading(nil, at: t0.addingTimeInterval(20)))
        XCTAssertNil(subscriptions.plan)
    }

    func testAReadingAfterThePaywallsStateStillBringsThePlan() throws {
        let (subscriptions, store) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        // The purchase's state, stamped when the App Store answered, then
        // the store's own report of it, read a moment before.
        XCTAssertTrue(subscriptions.record(state(.trial, at: t0.addingTimeInterval(10))))
        XCTAssertFalse(subscriptions.record(SubscriptionReading(state: state(.trial, at: t0.addingTimeInterval(9)),
                                                                plan: .yearly)))
        XCTAssertEqual(subscriptions.plan, .yearly)
        XCTAssertEqual(try store.read(.subscription)?.checkedAt, t0.addingTimeInterval(10))
    }

    func testStartingReadsThePlanAndFollowsChanges() async throws {
        let (subscriptions, _) = try makeSubscriptions()
        let backend = IdleBackend()
        backend.current = reading(.monthly, at: t0)
        subscriptions.start(with: backend)
        try await waitUntil { subscriptions.plan == .monthly }

        backend.send(reading(.yearly, at: t0.addingTimeInterval(5)))
        try await waitUntil { subscriptions.plan == .yearly }
    }

    private func waitUntil(_ condition: () throws -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out", file: file, line: line)
    }
}

/// A backend that sells the fixture plans, buys nothing and reports the
/// readings it is sent.
@MainActor
private final class IdleBackend: PurchaseBackend {
    private(set) var loadedOffers: [PlanOffer]?
    private(set) var offersAsked = 0
    var current = SubscriptionReading(state: SubscriptionState(status: .none, checkedAt: .distantPast))
    private let failsReading: Bool
    private let broadcast = Broadcast<SubscriptionReading>()

    init(failsReading: Bool = false) {
        self.failsReading = failsReading
    }

    func offers() async throws -> [PlanOffer] {
        offersAsked += 1
        loadedOffers = FixtureBackend.offers
        return FixtureBackend.offers
    }
    func purchase(_ plan: Plan) async throws -> PurchaseOutcome { .cancelled }
    func restore() async throws -> SubscriptionState { current.state }
    func currentState() async throws -> SubscriptionState { current.state }
    func stateChanges() -> AsyncStream<SubscriptionState> { readingChanges().mapped { $0.state } }
    func currentReading() async throws -> SubscriptionReading {
        if failsReading { throw URLError(.notConnectedToInternet) }
        return current
    }
    func readingChanges() -> AsyncStream<SubscriptionReading> { broadcast.stream() }
    func send(_ reading: SubscriptionReading) { broadcast.send(reading) }
}

/// Stands in for the notification center: what was added, what is pending
/// now, and adds that can be held part-way.
@MainActor
private final class ReminderCenter {
    var permission: TrialReminder.Permission = .allowed
    private(set) var asks = 0
    private(set) var cancels = 0
    private(set) var scheduled: [(date: Date, body: String)] = []
    var pending: (date: Date, body: String)?
    var holdsAdds = false
    private var held: [CheckedContinuation<Void, Never>] = []
    var heldAdds: Int { held.count }

    var reminder: TrialReminder {
        TrialReminder(
            permission: { [unowned self] in self.permission },
            askPermission: { [unowned self] in
                self.asks += 1
                return true
            },
            add: { [unowned self] date, body in
                if self.holdsAdds { await withCheckedContinuation { self.held.append($0) } }
                self.scheduled.append((date, body))
                self.pending = (date, body)
            },
            cancel: { [unowned self] in
                self.cancels += 1
                self.pending = nil
            }
        )
    }

    func releaseAdds() {
        holdsAdds = false
        held.forEach { $0.resume() }
        held = []
    }
}
