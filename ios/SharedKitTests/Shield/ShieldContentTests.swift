// ShieldContentTests.swift
import XCTest
@testable import SharedKit

/// What the shield says for each state, and its words in English (the
/// simulator's language), from `ShieldContent.xcstrings`.
final class ShieldContentTests: StoreTestCase {
    /// Thursday, December 17 2026, 2 PM in Chicago.
    private func thursday() throws -> Date { try Counting.time("2026-12-17T20:00:00Z") }

    /// Today's record with `count` commits, each pushed at 1 PM.
    private func today(_ count: Int, day: String = "2026-12-17") throws -> DayRecord {
        let time = try Counting.time("2026-12-17T19:00:00Z")
        return DayRecord(day: try Counting.day(day),
                         commits: try (0..<count).map { try Counting.direct($0 + 1, at: time) })
    }

    private func shield(_ today: DayRecord?, goal: Int = 5, lock: LockReason? = .goalNotMet,
                         canOpenShipped: Bool = true) throws -> ShieldContent {
        try ShieldContent.make(settings: Counting.settings(goal: goal), today: today,
                               lastLock: lock.map { LockOutcome(reason: $0) }, at: thursday(),
                               timeZone: Counting.chicago(), canOpenShipped: canOpenShipped)
    }

    // MARK: Commits left

    func testFiveLeft() throws {
        let content = try shield(nil)
        XCTAssertEqual(content, ShieldContent(message: .commitsLeft(left: 5, counted: 0, goal: 5), button: .close))
        XCTAssertEqual(content.title, "5 more commits")
        XCTAssertEqual(content.subtitle, "0 of 5 shipped today. Hit 5 to unlock.")
        XCTAssertEqual(content.buttonLabel, "Close")
    }

    func testTwoLeftAsOnTheBoard() throws {
        let content = try shield(today(3))
        XCTAssertEqual(content.message, .commitsLeft(left: 2, counted: 3, goal: 5))
        XCTAssertEqual(content.title, "2 more commits")
        XCTAssertEqual(content.subtitle, "3 of 5 shipped today. Hit 5 to unlock.")
    }

    func testOneLeftIsSingular() throws {
        let content = try shield(today(4))
        XCTAssertEqual(content.message, .commitsLeft(left: 1, counted: 4, goal: 5))
        XCTAssertEqual(content.title, "1 more commit")
        XCTAssertEqual(content.subtitle, "4 of 5 shipped today. Hit 5 to unlock.")
    }

    func testAGoalOfOne() throws {
        let content = try shield(nil, goal: 1)
        XCTAssertEqual(content.message, .commitsLeft(left: 1, counted: 0, goal: 1))
        XCTAssertEqual(content.title, "1 more commit")
        XCTAssertEqual(content.subtitle, "0 of 1 shipped today. Hit 1 to unlock.")
        XCTAssertEqual(content.buttonLabel, "Close")
    }

    func testAnotherDaysRecordSaysNothingAboutToday() throws {
        let content = try shield(today(3, day: "2026-12-16"))
        XCTAssertEqual(content.message, .commitsLeft(left: 5, counted: 0, goal: 5))
    }

    /// As the lock reads it: after a move west, today can hold a close from
    /// when it first ended.
    func testTodayCountsItsCommitsEvenIfItWasClosed() throws {
        var record = try today(3)
        record.close = DayClose(goal: 5, counted: 1, kind: .counting, closedAt: try thursday())
        XCTAssertEqual(try shield(record).message, .commitsLeft(left: 2, counted: 3, goal: 5))
    }

    // MARK: Reconnect

    func testReconnectWhereTheButtonCanOpenShipped() throws {
        let content = try shield(today(3), lock: .reconnect)
        XCTAssertEqual(content, ShieldContent(message: .reconnect, button: .reconnect))
        XCTAssertEqual(content.title, "Reconnect GitHub")
        XCTAssertEqual(content.subtitle, "Shipped can’t see your commits. Open Shipped to reconnect GitHub.")
        XCTAssertEqual(content.buttonLabel, "Reconnect GitHub")
    }

    /// Before iOS 26.5 the button can only close the app, and says so.
    func testReconnectWhereItCantSaysClose() throws {
        let content = try shield(today(3), lock: .reconnect, canOpenShipped: false)
        XCTAssertEqual(content, ShieldContent(message: .reconnect, button: .close))
        XCTAssertEqual(content.title, "Reconnect GitHub")
        XCTAssertEqual(content.subtitle, "Shipped can’t see your commits. Open Shipped to reconnect GitHub.")
        XCTAssertEqual(content.buttonLabel, "Close")
    }

    // MARK: Met, with the shield still up

    func testTheGoalMetSaysSoAndOffersToGoOn() throws {
        let content = try shield(today(5))
        XCTAssertEqual(content, ShieldContent(message: .goalMet(counted: 5, goal: 5), button: .continue))
        XCTAssertEqual(content.title, "Goal met")
        XCTAssertEqual(content.subtitle, "5 of 5 shipped today.")
        XCTAssertEqual(content.buttonLabel, "Continue")
    }

    func testTheGoalMetComesBeforeReconnect() throws {
        XCTAssertEqual(try shield(today(6), lock: .reconnect).message, .goalMet(counted: 6, goal: 5))
    }

    // MARK: From the store

    func testReadsTheStore() throws {
        let store = try makeStore()
        let settings = try Counting.settings(goal: 5)
        let record = try today(3)
        try store.write { transaction in
            try transaction.write(.settings, settings)
            try transaction.write(.day(record.day), record)
            try transaction.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .goalNotMet) }
        }
        let content = ShieldContent.read(from: { store }, at: try thursday(), timeZone: try Counting.chicago(),
                                         canOpenShipped: false)
        XCTAssertEqual(content.message, .commitsLeft(left: 2, counted: 3, goal: 5))

        try store.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .reconnect) }
        let reconnect = ShieldContent.read(from: { store }, at: try thursday(), timeZone: try Counting.chicago(),
                                           canOpenShipped: true)
        XCTAssertEqual(reconnect, ShieldContent(message: .reconnect, button: .reconnect))
    }

    func testAStoreThatCantBeReadStillGivesAShield() throws {
        struct Unreadable: Error {}
        let content = ShieldContent.read(from: { throw Unreadable() }, canOpenShipped: true)
        XCTAssertEqual(content, ShieldContent(message: .unreadable, button: .close))
        XCTAssertEqual(content.title, "Shipped")
        XCTAssertNil(content.subtitle)
        XCTAssertEqual(content.buttonLabel, "Close")
    }
}
