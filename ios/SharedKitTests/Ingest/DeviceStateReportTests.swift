// DeviceStateReportTests.swift
import XCTest
@testable import SharedKit

/// What the device tells the Worker after an arrival, and when.
final class DeviceStateReportTests: IngestTestCase {
    private final class Sent: @unchecked Sendable {
        var states: [DeviceStateRequest] = []
        var fails = false
    }

    private struct Failure: Error {}

    private let sent = Sent()

    @discardableResult
    private func report(at time: String, notificationsAllowed: Bool = true,
                        keys: [LinkKey]? = nil) async throws -> Bool {
        let keys = try keys ?? [key("a")]
        return try await DeviceStateReport.sendIfChanged(store: store, keys: keys, now: Counting.time(time),
                                                         timeZone: chicago,
                                                         notificationsAllowed: notificationsAllowed) { state, _ in
            if self.sent.fails { throw Failure() }
            self.sent.states.append(state)
        }
    }

    private func add(_ commits: [WireCommit], at time: String) throws {
        try push(PushPayload(commits: commits), at: time)
    }

    func testReportsCommitsLeftUntilTheGoalThenGoalMetUntilTheDayEnd() async throws {
        try await report(at: "2026-12-16T15:00:00Z")
        try add([wire(1, at: "2026-12-16T15:00:00Z")], at: "2026-12-16T15:00:05Z")
        try await report(at: "2026-12-16T15:00:05Z")
        try add([wire(2, at: "2026-12-16T16:00:00Z")], at: "2026-12-16T16:00:05Z")
        try await report(at: "2026-12-16T16:00:05Z")

        XCTAssertEqual(sent.states.map(\.commitsLeft), [2, 1, 0])
        XCTAssertEqual(sent.states.map(\.goalMetUntil), [nil, nil, try Counting.time("2026-12-17T10:00:00Z")])
        let deviceID = try store.read(.deviceSetup).deviceID
        XCTAssertEqual(Set(sent.states.map(\.deviceId)), [deviceID])
    }

    func testSendsOnlyWhenTheStateChanged() async throws {
        let first = try await report(at: "2026-12-16T15:00:00Z")
        let second = try await report(at: "2026-12-16T15:05:00Z")
        XCTAssertTrue(first)
        XCTAssertFalse(second)
        XCTAssertEqual(sent.states.count, 1)
    }

    func testAFailedCallIsSentAgainAtTheNextArrival() async throws {
        sent.fails = true
        do {
            try await report(at: "2026-12-16T15:00:00Z")
            XCTFail("expected the failure")
        } catch is Failure {}
        XCTAssertNil(try store.read(.deviceMarkers).reportedState)

        sent.fails = false
        try await report(at: "2026-12-16T15:05:00Z")
        XCTAssertEqual(sent.states.count, 1)
        XCTAssertEqual(try store.read(.deviceMarkers).reportedState, sent.states.last)
    }

    func testWithdrawsGoalMetWhenARaisedGoalIsNoLongerMet() async throws {
        try add([wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:01:00Z")], at: "2026-12-16T15:01:05Z")
        try await report(at: "2026-12-16T15:01:05Z")
        try store.update(.settings) { $0.goal = Counting.stamped(3) }
        try await report(at: "2026-12-16T15:10:00Z")

        XCTAssertNotNil(sent.states.first?.goalMetUntil)
        XCTAssertNil(sent.states.last?.goalMetUntil)
        XCTAssertEqual(sent.states.last?.commitsLeft, 1)
    }

    func testSetsGoalMetWhenALoweredGoalIsMet() async throws {
        try add([wire(1, at: "2026-12-16T15:00:00Z")], at: "2026-12-16T15:00:05Z")
        try await report(at: "2026-12-16T15:00:05Z")
        try store.update(.settings) { $0.goal = Counting.stamped(1) }
        try await report(at: "2026-12-16T15:10:00Z")

        XCTAssertNil(sent.states.first?.goalMetUntil)
        XCTAssertEqual(sent.states.first?.commitsLeft, 1)
        XCTAssertEqual(sent.states.last?.goalMetUntil, try Counting.time("2026-12-17T10:00:00Z"))
        XCTAssertEqual(sent.states.last?.commitsLeft, 0)
    }

    func testMovesGoalMetUntilWithTheDayEnd() async throws {
        try add([wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:01:00Z")], at: "2026-12-16T15:01:05Z")
        try await report(at: "2026-12-16T15:01:05Z")
        let sixAM = try XCTUnwrap(DayEnd(minutesAfterMidnight: 6 * 60))
        try store.update(.settings) { $0.dayEnd = Counting.stamped(sixAM) }
        try await report(at: "2026-12-16T15:10:00Z")

        XCTAssertEqual(sent.states.map(\.goalMetUntil),
                       [try Counting.time("2026-12-17T10:00:00Z"), try Counting.time("2026-12-17T12:00:00Z")])
    }

    func testPushModeFollowsTheChoiceThisDevicesSwitchAndIOS() async throws {
        try store.update(.settings) { $0.notifications = Counting.stamped(.bigMoments) }
        try await report(at: "2026-12-16T15:00:00Z")
        try store.update(.deviceSetup) { $0.notifyOnThisDevice = true }
        try await report(at: "2026-12-16T15:01:00Z")
        try await report(at: "2026-12-16T15:02:00Z", notificationsAllowed: false)

        XCTAssertEqual(sent.states.map(\.pushMode), [.never, .bigMoments, .never])
    }

    func testSendsNothingWithoutALinkKey() async throws {
        let sentAny = try await report(at: "2026-12-16T15:00:00Z", keys: [])
        XCTAssertFalse(sentAny)
        XCTAssertTrue(sent.states.isEmpty)
    }
}
