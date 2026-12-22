// ShieldButtonTests.swift
import XCTest
@testable import SharedKit

/// A press of the shield's button over a store in a temporary folder, with
/// a fake log and a fake shield. The device has a goal of 2, and December
/// 16, 2026 is today (see `IngestTestCase`).
final class ShieldButtonTests: IngestTestCase {
    private typealias Log = @Sendable (Date?, [LinkKey]) async throws -> LogResponse

    private let noon = "2026-12-16T18:00:00Z"

    /// Puts the shield up, as the last decision before the press did.
    private func lock() throws {
        let outcome = try LockEnforcer.run(.appOpen, store: store, now: Counting.time("2026-12-16T17:00:00Z"),
                                           timeZone: chicago, shield: shield, scheduler: scheduler)
        XCTAssertTrue(outcome.isLocked)
        XCTAssertEqual(shield.lastLocked, true)
    }

    private func press(canOpenShipped: Bool = true, deadline: TimeInterval = 30,
                       log: @escaping Log) async throws -> ShieldButton.Press {
        let now = try Counting.time(noon)
        let keys = [Counting.isaac: try key("a")]
        let store: SharedStore = self.store, zone: TimeZone = chicago
        return await ShieldButton.press(canOpenShipped: canOpenShipped, deadline: deadline, catchUp: {
            try await ShieldButton.catchUp(store: store, keys: { keys }, now: now, timeZone: zone, log: log)
        }, decide: {
            try LockEnforcer.run(.shieldButton, store: store, now: now, timeZone: zone, shield: self.shield,
                                 scheduler: self.scheduler)
        })
    }

    /// A log that answers with `commits`.
    private func answering(_ commits: [WireCommit]) throws -> Log {
        let answer = try log(commits, asOf: noon)
        return { _, _ in answer }
    }

    private var offline: Log { { _, _ in throw WorkerError.unreachable } }

    // MARK: The three answers

    func testMetAfterTheCatchUpOpensTheApp() async throws {
        try lock()
        let commits = try [wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:30:00Z")]
        let answer = try await press(log: answering(commits))

        XCTAssertEqual(answer, .appOpens)
        XCTAssertEqual(try counted(), 2)
        XCTAssertEqual(shield.lastLocked, false)
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock?.reason, .goalMet)
    }

    func testNotMetClosesTheApp() async throws {
        try lock()
        let answer = try await press(log: answering([wire(1, at: "2026-12-16T15:00:00Z")]))

        XCTAssertEqual(answer, .closeApp)
        XCTAssertEqual(try counted(), 1)
        XCTAssertEqual(shield.lastLocked, true)
    }

    func testOfflineClosesTheAppAsNotMet() async throws {
        try lock()
        let answer = try await press(log: offline)

        XCTAssertEqual(answer, .closeApp)
        XCTAssertEqual(try counted(), 0)
        XCTAssertEqual(shield.lastLocked, true)
    }

    /// A process that can't lift the shield, as the notification extension,
    /// counted the last commit: the press lifts it without the Worker.
    func testCommitsAlreadyOnTheDeviceOpenTheApp() async throws {
        try lock()
        let commits = try [wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:30:00Z")]
        try Arrival.take(Arrival.Contents(commits: commits), store: store, now: Counting.time("2026-12-16T15:31:00Z"),
                         timeZone: chicago)
        XCTAssertEqual(shield.lastLocked, true)

        let answer = try await press(log: offline)
        XCTAssertEqual(answer, .appOpens)
        XCTAssertEqual(shield.lastLocked, false)
    }

    /// The first press came before the commit reached the log. The second,
    /// seconds later, asks again.
    func testAPressRightAfterAnotherStillAsks() async throws {
        try lock()
        let first = try await press(log: answering([wire(1, at: "2026-12-16T15:00:00Z")]))
        XCTAssertEqual(first, .closeApp)

        let commits = try [wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:30:00Z")]
        let second = try await press(log: answering(commits))
        XCTAssertEqual(second, .appOpens)
        XCTAssertEqual(try counted(), 2)
    }

    // MARK: Waiting

    func testALogThatDoesntAnswerIsLeftAtTheDeadline() async throws {
        try lock()
        let late = try log([wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:30:00Z")], asOf: noon)
        let started = Date()
        let answer = try await press(deadline: 0.05) { _, _ in
            try await Task.sleep(for: .seconds(60))
            return late
        }

        XCTAssertEqual(answer, .closeApp)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20)
        XCTAssertEqual(try counted(), 0, "the answer never came, so nothing was added")
    }

    // MARK: Reconnect

    private func breakTheAccount() throws {
        let broken = try Counting.account(Counting.isaac, state: .needsReconnect)
        try store.update(.settings) { $0.accounts = [broken] }
        try lock()
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock?.reason, .reconnect)
    }

    func testReconnectOpensShippedWhereTheButtonCan() async throws {
        try breakTheAccount()
        let answer = try await press(canOpenShipped: true, log: offline)
        XCTAssertEqual(answer, .openShipped)
        XCTAssertEqual(shield.lastLocked, true)
    }

    func testReconnectOnlyClosesTheAppWhereItCant() async throws {
        try breakTheAccount()
        let answer = try await press(canOpenShipped: false, log: offline)
        XCTAssertEqual(answer, .closeApp)
    }

    // MARK: Failures

    /// `LockEnforcer.run` takes the shield down before it throws.
    func testADecisionThatFailsLeavesTheAppOpen() async {
        struct Unreadable: Error {}
        let answer = await ShieldButton.press(canOpenShipped: true, deadline: 30,
                                             catchUp: { .notAsked }, decide: { throw Unreadable() })
        XCTAssertEqual(answer, .appOpens)
    }

    func testACatchUpThatThrowsStillDecides() async throws {
        try lock()
        let answer = try await press { _, _ in
            throw WorkerError.worker(ErrorBody(code: .appCheckFailed), status: 401)
        }
        XCTAssertEqual(answer, .closeApp)
        XCTAssertEqual(try account()?.state, .active, "a refused token says nothing about the account")
    }
}
