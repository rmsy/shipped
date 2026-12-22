// ShieldContentTests.swift
import XCTest
@testable import SharedKit

/// What the shield says for each state, and its words in English (the
/// simulator's language), from `ShieldContent.xcstrings`.
final class ShieldContentTests: StoreTestCase {
    private func shield(_ counted: Int, of goal: Int = 5, lock: LockReason? = .goalNotMet,
                        canOpenShipped: Bool = true) -> ShieldContent {
        ShieldContent.make(counted: counted, goal: goal, lastLock: lock.map { LockOutcome(reason: $0) },
                           canOpenShipped: canOpenShipped)
    }

    // MARK: Commits left

    func testFiveLeft() {
        let content = shield(0)
        XCTAssertEqual(content, .commitsLeft(counted: 0, goal: 5))
        XCTAssertEqual(content.title, "5 more commits")
        XCTAssertEqual(content.subtitle, "0 of 5 shipped today. Hit 5 to unlock.")
        XCTAssertEqual(content.buttonLabel, "Close")
    }

    func testTwoLeftAsOnTheBoard() {
        let content = shield(3)
        XCTAssertEqual(content.title, "2 more commits")
        XCTAssertEqual(content.subtitle, "3 of 5 shipped today. Hit 5 to unlock.")
    }

    func testOneLeftIsSingular() {
        let content = shield(4)
        XCTAssertEqual(content.title, "1 more commit")
        XCTAssertEqual(content.subtitle, "4 of 5 shipped today. Hit 5 to unlock.")
    }

    func testAGoalOfOne() {
        let content = shield(0, of: 1)
        XCTAssertEqual(content, .commitsLeft(counted: 0, goal: 1))
        XCTAssertEqual(content.title, "1 more commit")
        XCTAssertEqual(content.subtitle, "0 of 1 shipped today. Hit 1 to unlock.")
        XCTAssertEqual(content.buttonLabel, "Close")
    }

    // MARK: Reconnect

    func testReconnectWhereTheButtonCanOpenShipped() {
        let content = shield(3, lock: .reconnect)
        XCTAssertEqual(content, .reconnect(opensShipped: true))
        XCTAssertEqual(content.title, "Reconnect GitHub")
        XCTAssertEqual(content.subtitle, "Shipped can’t see your commits. Open Shipped to reconnect GitHub.")
        XCTAssertEqual(content.buttonLabel, "Reconnect GitHub")
    }

    /// Before iOS 26.5 the button can only close the app, and says so.
    func testReconnectWhereItCantSaysClose() {
        let content = shield(3, lock: .reconnect, canOpenShipped: false)
        XCTAssertEqual(content, .reconnect(opensShipped: false))
        XCTAssertEqual(content.title, "Reconnect GitHub")
        XCTAssertEqual(content.subtitle, "Shipped can’t see your commits. Open Shipped to reconnect GitHub.")
        XCTAssertEqual(content.buttonLabel, "Close")
    }

    // MARK: Met, with the shield still up

    func testTheGoalMetSaysSoAndOffersToGoOn() {
        let content = shield(5)
        XCTAssertEqual(content, .goalMet(counted: 5, goal: 5))
        XCTAssertEqual(content.title, "Goal met")
        XCTAssertEqual(content.subtitle, "5 of 5 shipped today.")
        XCTAssertEqual(content.buttonLabel, "Continue")
    }

    func testTheGoalMetComesBeforeReconnect() {
        XCTAssertEqual(shield(6, lock: .reconnect), .goalMet(counted: 6, goal: 5))
    }

    // MARK: From the store

    /// Thursday, December 17 2026, 2 PM in Chicago.
    private func read(_ store: SharedStore, canOpenShipped: Bool = false) throws -> ShieldContent {
        ShieldContent.read(from: { store }, at: try Counting.time("2026-12-17T20:00:00Z"),
                           timeZone: try Counting.chicago(), canOpenShipped: canOpenShipped)
    }

    /// A store with a goal of 5 and three commits today.
    private func storeWithThreeOfFive() throws -> SharedStore {
        let store = try makeStore()
        let settings = try Counting.settings(goal: 5)
        let today = try Lock.record("2026-12-17", commits: 3, at: "2026-12-17T19:00:00Z")
        try store.write { transaction in
            try transaction.write(.settings, settings)
            try transaction.write(.day(today.day), today)
            try transaction.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .goalNotMet) }
        }
        return store
    }

    func testReadsTodaysCountTheGoalAndTheLastDecision() throws {
        let store = try storeWithThreeOfFive()
        XCTAssertEqual(try read(store), .commitsLeft(counted: 3, goal: 5))

        try store.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .reconnect) }
        XCTAssertEqual(try read(store, canOpenShipped: true), .reconnect(opensShipped: true))
    }

    /// As the lock reads it: after a move west, today can hold a close from
    /// when it first ended.
    func testTodayCountsItsCommitsEvenIfItWasClosed() throws {
        let store = try storeWithThreeOfFive()
        let closedAt = try Counting.time("2026-12-17T12:00:00Z")
        try store.update(.day(Counting.day("2026-12-17"))) {
            $0.close = DayClose(goal: 5, counted: 1, kind: .counting, closedAt: closedAt)
        }
        XCTAssertEqual(try read(store), .commitsLeft(counted: 3, goal: 5))
    }

    func testAStoreThatCantBeReadStillGivesAShield() {
        struct Unreadable: Error {}
        let content = ShieldContent.read(from: { throw Unreadable() }, canOpenShipped: true)
        XCTAssertEqual(content, .unreadable)
        XCTAssertEqual(content.title, "Shipped")
        XCTAssertNil(content.subtitle)
        XCTAssertEqual(content.buttonLabel, "Close")
    }
}
