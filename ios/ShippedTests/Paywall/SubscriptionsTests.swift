// SubscriptionsTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The subscription service keeps the state in a shared store in a
/// temporary folder: written on each change of standing, never undone by an
/// older answer, and nothing before it starts.
@MainActor
final class SubscriptionsTests: XCTestCase {
    private var directory: URL!
    private let t0 = Date(timeIntervalSince1970: 1_797_350_531)
    private var cancels = 0

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SubscriptionsTests-\(UUID().uuidString)", isDirectory: true)
        cancels = 0
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try super.tearDownWithError()
    }

    private func makeSubscriptions() throws -> (Subscriptions, SharedStore) {
        let store = try SharedStore.open(directory: directory)
        let reminder = TrialReminder(permission: { .allowed }, askPermission: { true }, add: { _, _ in },
                                     cancel: { [unowned self] in self.cancels += 1 })
        return (Subscriptions(open: { store }, reminder: reminder), store)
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

    func testTheReminderGoesOnceThereIsNoTrial() throws {
        let (subscriptions, _) = try makeSubscriptions()
        subscriptions.start(with: IdleBackend())
        subscriptions.record(state(.trial, at: t0))
        XCTAssertEqual(cancels, 0)
        subscriptions.record(state(.active, at: t0.addingTimeInterval(1), expires: 365 * 86_400))
        XCTAssertEqual(cancels, 1)
    }

    func testStartingReadsTheStateAndFollowsChanges() async throws {
        let (subscriptions, store) = try makeSubscriptions()
        let backend = IdleBackend()
        backend.current = state(.none, at: t0)
        subscriptions.start(with: backend)
        try await waitUntil { try store.read(.subscription)?.status == SubscriptionState.Status.none }

        backend.send(state(.trial, at: t0.addingTimeInterval(5)))
        try await waitUntil { try store.read(.subscription)?.status == .trial }
    }

    private func waitUntil(_ condition: () throws -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out", file: file, line: line)
    }
}

/// A backend that sells nothing and reports the states it is sent.
@MainActor
private final class IdleBackend: PurchaseBackend {
    let loadedOffers: [PlanOffer]? = nil
    var current = SubscriptionState(status: .none, checkedAt: .distantPast)
    private let broadcast = StateBroadcast()

    func offers() async throws -> [PlanOffer] { [] }
    func purchase(_ plan: Plan) async throws -> PurchaseOutcome { .cancelled }
    func restore() async throws -> SubscriptionState { current }
    func currentState() async throws -> SubscriptionState { current }
    func stateChanges() -> AsyncStream<SubscriptionState> { broadcast.stream() }
    func send(_ state: SubscriptionState) { broadcast.send(state) }
}
