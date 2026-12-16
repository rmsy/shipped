// RecapRulesTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// Each line of "when it plays" and "when it doesn't" from #113.
final class RecapRulesTests: XCTestCase {
    private let today = DayKey(year: 2026, month: 12, day: 17)!
    private let yesterday = DayKey(year: 2026, month: 12, day: 16)!
    private let metAt = Date(timeIntervalSince1970: 1_797_500_000)

    private func record(met: Bool = true, seen: Bool = false, day: DayKey? = nil) -> DayRecord {
        DayRecord(day: day ?? today, goalMetAt: met ? metAt : nil,
                  recapSeenAt: seen ? metAt.addingTimeInterval(60) : nil)
    }

    // MARK: When it plays

    func testPlaysTheFirstTimeInTheForegroundAfterTheGoalIsMet() {
        XCTAssertTrue(RecapRules.shouldPlay(.foreground, today: record(), isGoalMet: true))
    }

    func testPlaysRightAwayWhenTheGoalIsMetWhileOpen() {
        // The same open screen, before and after the commit that meets it.
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: record(met: false), isGoalMet: false))
        XCTAssertTrue(RecapRules.shouldPlay(.foreground, today: record(), isGoalMet: true))
    }

    func testPlaysStraightAwayFromTheGoalMetNotification() {
        XCTAssertTrue(RecapRules.shouldPlay(.notification(today), today: record(), isGoalMet: true))
    }

    func testAGoalRaisedAfterItWasMetStillPlays() {
        XCTAssertTrue(RecapRules.shouldPlay(.foreground, today: record(), isGoalMet: false))
    }

    func testReplayPlaysAsOftenAsTheUserLikes() {
        XCTAssertTrue(RecapRules.shouldPlay(.replay, today: record(seen: true), isGoalMet: true))
        XCTAssertTrue(RecapRules.shouldPlay(.replay, today: record(seen: true), isGoalMet: true, shownToday: today))
    }

    // MARK: When it doesn't

    func testNotBeforeTheGoalIsMet() {
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: record(met: false), isGoalMet: false))
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: record(met: false), isGoalMet: nil))
        XCTAssertFalse(RecapRules.shouldPlay(.notification(today), today: record(met: false), isGoalMet: false))
        XCTAssertFalse(RecapRules.shouldPlay(.replay, today: record(met: false), isGoalMet: false))
    }

    func testNotWhileTodayIsUnknown() {
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: nil, isGoalMet: true))
        XCTAssertFalse(RecapRules.shouldPlay(.replay, today: nil, isGoalMet: true))
    }

    func testNotOnALaterOpenOnceSeen() {
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: record(seen: true), isGoalMet: true))
        XCTAssertFalse(RecapRules.shouldPlay(.notification(today), today: record(seen: true), isGoalMet: true))
    }

    func testNotOnALaterOpenOnceDismissedEvenBeforeTheSeenWriteLands() {
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: record(), isGoalMet: true, shownToday: today))
    }

    func testShownOnAnEarlierDayDoesNotStopToday() {
        XCTAssertTrue(RecapRules.shouldPlay(.foreground, today: record(), isGoalMet: true, shownToday: yesterday))
    }

    func testARecapMissedBeforeTheDayEndedIsNotShownTheNextDay() {
        // Yesterday's goal was met and its recap never seen; today's isn't met.
        let next = DayRecord(day: today)
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: next, isGoalMet: false))
        // Yesterday's notification, tapped today.
        XCTAssertFalse(RecapRules.shouldPlay(.notification(yesterday), today: record(), isGoalMet: true))
    }

    func testNotOnASecondDeviceOnceSeenOnAnother() {
        // The other device's "seen" arrives in the synced day record.
        let synced = record(seen: true)
        XCTAssertFalse(RecapRules.shouldPlay(.foreground, today: synced, isGoalMet: true))
    }
}

@MainActor
final class RecapSeenTests: XCTestCase {
    func testTheFakeStoreKeepsTheFirstSeenTime() throws {
        let store = FakeStore(.goalMet)
        let today = try XCTUnwrap(store.snapshot.days.last?.day)
        let first = store.now
        try store.save(.recapSeen(today, at: first))
        try store.save(.recapSeen(today, at: first.addingTimeInterval(600)))
        XCTAssertEqual(store.snapshot.days.last?.recapSeenAt, first)
    }

    func testSeenOnAnotherDeviceIsInTheFixture() {
        let store = FakeStore(.goalMetSeen)
        XCTAssertNotNil(store.snapshot.days.last?.recapSeenAt)
        XCTAssertNil(FakeStore(.goalMet).snapshot.days.last?.recapSeenAt)
    }
}
