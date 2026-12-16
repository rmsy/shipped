// YouNumbersTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The numbers You shows, from the model on the fixtures it opens on, and
/// what You leaves out. How the model works out the streaks and the year is
/// in `AppModelTests`; the screen itself is rendered on each fixture by
/// `SceneRenderTests`.
@MainActor
final class YouNumbersTests: XCTestCase {
    private let zones = ["America/Chicago", "Pacific/Auckland", "UTC"].compactMap(TimeZone.init(identifier:))

    /// You's numbers for `fixture`, after `change`, as the screen reads them.
    private func numbers(_ fixture: Fixture, in zone: TimeZone = .current,
                         change: (inout AppSnapshot) -> Void = { _ in }) throws -> YouNumbers {
        let now = Fixture.now(in: zone)
        var snapshot = fixture.snapshot(now: now, timeZone: zone)
        change(&snapshot)
        let model = AppModel(source: FakeStore(snapshot, now: now, timeZone: zone))
        return try XCTUnwrap(YouNumbers(model))
    }

    private func streak(_ length: Int) throws -> Streak {
        let day = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 17))
        return Streak(first: day.adding(days: 1 - length) ?? day, last: day, length: length)
    }

    func testAYearOfHistoryShowsAllFourNumbers() throws {
        for zone in zones {
            let numbers = try numbers(.yearOfHistory, in: zone)
            XCTAssertEqual(numbers.currentStreak, 9, "\(zone)")
            XCTAssertEqual(numbers.longestStreak, 31, "\(zone)")
            // 1,467 before today and 3 today, over January 1 to December 17.
            XCTAssertEqual(numbers.commitsThisYear, 1_470, "\(zone)")
            XCTAssertEqual(try XCTUnwrap(numbers.averagePerDay), 1_470.0 / 351, accuracy: 0.0001, "\(zone)")
            XCTAssertTrue(numbers.canShareStreak, "\(zone)")
        }
    }

    func testMeetingTodaysGoalAddsTodayToTheStreak() throws {
        let numbers = try numbers(.yearOfHistory) { snapshot in
            snapshot.settings.goal = Stamped(3, changedAt: Fixture.now(in: .current))
        }
        XCTAssertEqual(numbers.currentStreak, 10)
        XCTAssertEqual(numbers.longestStreak, 31)
        XCTAssertEqual(numbers.commitsThisYear, 1_470)
    }

    func testTheFirstDayLeavesOutWhatCannotBeWorkedOutYet() throws {
        let numbers = try numbers(.firstDay)
        XCTAssertEqual(numbers.currentStreak, 0)
        XCTAssertNil(numbers.longestStreak, "No streak yet, so no longest one")
        XCTAssertEqual(numbers.commitsThisYear, 0)
        XCTAssertNil(numbers.averagePerDay, "An average of today alone isn't shown")
        XCTAssertFalse(numbers.canShareStreak)
    }

    func testTheFirstDayWithItsGoalMetHasAStreakToShare() throws {
        let day = try streak(1)
        let numbers = YouNumbers(streaks: StreakSummary(current: day, longest: day),
                                 year: Stats.YearSoFar(year: 2026, total: 3, days: 1))
        XCTAssertEqual(numbers.currentStreak, 1)
        XCTAssertEqual(numbers.longestStreak, 1)
        XCTAssertEqual(numbers.commitsThisYear, 3)
        XCTAssertNil(numbers.averagePerDay)
        XCTAssertTrue(numbers.canShareStreak)
    }

    func testAStreakThatEndedKeepsTheLongestAndHidesShare() throws {
        let numbers = try numbers(.streakEnded)
        XCTAssertEqual(numbers.currentStreak, 0)
        XCTAssertEqual(numbers.longestStreak, 27)
        XCTAssertFalse(numbers.canShareStreak)
        XCTAssertNotNil(numbers.averagePerDay)
    }

    func testAnUnknownCountForTodayLeavesOutTheYear() throws {
        let numbers = YouNumbers(streaks: StreakSummary(current: try streak(9), longest: try streak(31)), year: nil)
        XCTAssertEqual(numbers.currentStreak, 9)
        XCTAssertEqual(numbers.longestStreak, 31)
        XCTAssertNil(numbers.commitsThisYear)
        XCTAssertNil(numbers.averagePerDay)
    }

    func testTheAverageShowsOnceAWholeDayIsOnRecord() throws {
        let numbers = YouNumbers(streaks: StreakSummary(), year: Stats.YearSoFar(year: 2027, total: 6, days: 2))
        XCTAssertEqual(numbers.currentStreak, 0)
        XCTAssertNil(numbers.longestStreak)
        XCTAssertEqual(numbers.commitsThisYear, 6)
        XCTAssertEqual(try XCTUnwrap(numbers.averagePerDay), 3, accuracy: 0.0001)
    }
}
