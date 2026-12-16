// YouNumbersTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The numbers You shows, on the fixtures it opens on. The screen itself is
/// rendered on each of them by `SceneRenderTests`.
@MainActor
final class YouNumbersTests: XCTestCase {
    private let zones = ["America/Chicago", "Pacific/Auckland", "UTC"].compactMap(TimeZone.init(identifier:))

    private func numbers(_ fixture: Fixture, in zone: TimeZone = .current, todayCount: Int?,
                         todayMet: Bool = false) throws -> YouNumbers {
        let snapshot = fixture.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        let today = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 17))
        return YouNumbers(days: snapshot.days, today: today, todayCount: todayCount, todayMet: todayMet,
                          goal: snapshot.settings.goal.value, countingDays: snapshot.settings.countingDays.value)
    }

    func testAYearOfHistoryShowsAllFourNumbers() throws {
        for zone in zones {
            let numbers = try numbers(.yearOfHistory, in: zone, todayCount: 3)
            XCTAssertEqual(numbers.currentStreak, 9, "\(zone)")
            XCTAssertEqual(numbers.longestStreak, 31, "\(zone)")
            // 1,467 before today and 3 today, over January 1 to December 17.
            XCTAssertEqual(numbers.commitsThisYear, 1_470, "\(zone)")
            XCTAssertEqual(try XCTUnwrap(numbers.averagePerDay), 1_470.0 / 351, accuracy: 0.0001, "\(zone)")
            XCTAssertTrue(numbers.canShareStreak, "\(zone)")
        }
    }

    func testMeetingTodaysGoalAddsTodayToTheStreak() throws {
        let numbers = try numbers(.yearOfHistory, todayCount: 5, todayMet: true)
        XCTAssertEqual(numbers.currentStreak, 10)
        XCTAssertEqual(numbers.longestStreak, 31)
        XCTAssertEqual(numbers.commitsThisYear, 1_472)
    }

    func testTheFirstDayLeavesOutWhatCannotBeWorkedOutYet() throws {
        let numbers = try numbers(.firstDay, todayCount: 0)
        XCTAssertEqual(numbers.currentStreak, 0)
        XCTAssertNil(numbers.longestStreak, "No streak yet, so no longest one")
        XCTAssertEqual(numbers.commitsThisYear, 0)
        XCTAssertNil(numbers.averagePerDay, "An average of today alone isn't shown")
        XCTAssertFalse(numbers.canShareStreak)
    }

    func testTheFirstDayWithItsGoalMetHasAStreakToShare() throws {
        let numbers = try numbers(.firstDay, todayCount: 3, todayMet: true)
        XCTAssertEqual(numbers.currentStreak, 1)
        XCTAssertEqual(numbers.longestStreak, 1)
        XCTAssertEqual(numbers.commitsThisYear, 3)
        XCTAssertNil(numbers.averagePerDay)
        XCTAssertTrue(numbers.canShareStreak)
    }

    func testAStreakThatEndedKeepsTheLongestAndHidesShare() throws {
        let numbers = try numbers(.streakEnded, todayCount: 0)
        XCTAssertEqual(numbers.currentStreak, 0)
        XCTAssertEqual(numbers.longestStreak, 27)
        XCTAssertFalse(numbers.canShareStreak)
        XCTAssertNotNil(numbers.averagePerDay)
    }

    func testAnUnknownCountForTodayLeavesOutTheYear() throws {
        let numbers = try numbers(.yearOfHistory, todayCount: nil)
        XCTAssertEqual(numbers.currentStreak, 9)
        XCTAssertEqual(numbers.longestStreak, 31)
        XCTAssertNil(numbers.commitsThisYear)
        XCTAssertNil(numbers.averagePerDay)
    }

    func testTheYearStartsOnJanuaryFirst() throws {
        // Records from last year count toward the streak but not this year.
        let today = try XCTUnwrap(DayKey(year: 2027, month: 1, day: 2))
        let days = try [(2026, 12, 31), (2027, 1, 1)].map { year, month, day in
            let key = try XCTUnwrap(DayKey(year: year, month: month, day: day))
            return DayRecord(day: key, close: DayClose(goal: 1, counted: 4, kind: .counting, closedAt: .distantPast))
        }
        let everyDay = try XCTUnwrap(CountingDays(Set(Weekday.allCases)))
        let numbers = YouNumbers(days: days, today: today, todayCount: 2, todayMet: true, goal: 1,
                                 countingDays: everyDay)
        XCTAssertEqual(numbers.currentStreak, 3)
        XCTAssertEqual(numbers.commitsThisYear, 6)
        XCTAssertEqual(try XCTUnwrap(numbers.averagePerDay), 3, accuracy: 0.0001)
    }

    func testTodayDoesNotAddToTheStreakOnceTheSubscriptionHasEnded() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        func state(_ status: SubscriptionState.Status) -> SubscriptionState {
            SubscriptionState(status: status, checkedAt: now)
        }
        XCTAssertTrue(YouNumbers.todayMet(isGoalMet: true, subscription: state(.active)))
        XCTAssertTrue(YouNumbers.todayMet(isGoalMet: true, subscription: state(.gracePeriod)))
        XCTAssertTrue(YouNumbers.todayMet(isGoalMet: true, subscription: state(.billingRetry)))
        XCTAssertTrue(YouNumbers.todayMet(isGoalMet: true, subscription: nil))
        XCTAssertFalse(YouNumbers.todayMet(isGoalMet: true, subscription: state(.expired)))
        XCTAssertFalse(YouNumbers.todayMet(isGoalMet: false, subscription: state(.active)))
        XCTAssertFalse(YouNumbers.todayMet(isGoalMet: nil, subscription: state(.active)))
    }
}
