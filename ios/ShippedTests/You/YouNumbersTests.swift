// YouNumbersTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What You shows of the model's streaks and year, and what it leaves out.
/// How the model works them out is in `AppModelTests`; the screen itself is
/// rendered on each fixture by `SceneRenderTests`.
@MainActor
final class YouNumbersTests: XCTestCase {
    private func numbers(_ fixture: Fixture) throws -> YouNumbers {
        try XCTUnwrap(YouNumbers(AppModel(source: FakeStore(fixture))))
    }

    /// A streak of `length` days ending on the fixtures' Thursday.
    private func streak(_ length: Int) -> Streak {
        let days = FixtureCalendar(timeZone: .current)
        return Streak(first: days.day(daysBeforeToday: length - 1), last: days.day(daysBeforeToday: 0), length: length)
    }

    func testAYearOfHistoryShowsAllFourNumbers() throws {
        let numbers = try numbers(.yearOfHistory)
        XCTAssertEqual(numbers.currentStreak, 9)
        XCTAssertEqual(numbers.longestStreak, 31)
        XCTAssertEqual(numbers.commitsThisYear, 1_470)
        XCTAssertEqual(try XCTUnwrap(numbers.averagePerDay), 1_470.0 / 351, accuracy: 0.0001)
        XCTAssertTrue(numbers.canShareStreak)
    }

    func testTheFirstDayLeavesOutWhatCannotBeWorkedOutYet() throws {
        let numbers = try numbers(.firstDay)
        XCTAssertEqual(numbers.currentStreak, 0)
        XCTAssertNil(numbers.longestStreak, "No streak yet, so no longest one")
        XCTAssertEqual(numbers.commitsThisYear, 0)
        XCTAssertNil(numbers.averagePerDay, "An average of today alone isn't shown")
        XCTAssertFalse(numbers.canShareStreak)
    }

    func testTheFirstDayWithItsGoalMetHasAStreakToShare() {
        let numbers = YouNumbers(streaks: StreakSummary(current: streak(1), longest: streak(1)),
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

    func testAnUnknownCountForTodayLeavesOutTheYear() {
        let numbers = YouNumbers(streaks: StreakSummary(current: streak(9), longest: streak(31)), year: nil)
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
