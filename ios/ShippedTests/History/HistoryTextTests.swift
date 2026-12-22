// HistoryTextTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What History says about a day, a week and the grid, and what it shows
/// on its fixtures. Rendering every fixture is `SceneRenderTests`' job.
@MainActor
final class HistoryTextTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private let zone = TimeZone(identifier: "America/Chicago")!
    private let today = DayKey(year: 2026, month: 12, day: 17)!

    func testTodaysSentenceSaysTheDateCountGoalAndWhatsLeft() {
        let day = HistoryDay(day: today, kind: .counting, isToday: true, count: 3, goal: 5)
        let sentence = HistoryText.sentence(day, timeZone: zone, locale: locale)
        XCTAssertTrue(sentence.hasPrefix("Today"), sentence)
        XCTAssertTrue(sentence.contains("Thursday, December 17"), sentence)
        XCTAssertTrue(sentence.contains("3 of 5 commits"), sentence)
        XCTAssertTrue(sentence.contains("2 to go"), sentence)
        XCTAssertEqual(HistoryText.title(day, timeZone: zone, locale: locale), "Today")
        XCTAssertEqual(HistoryText.unit(day, count: 3), "of 5 commits")
    }

    func testEveryKindOfPastDayHasItsOwnStatus() {
        let past = DayKey(year: 2026, month: 12, day: 10)!
        let kinds: [(HistoryDay.Kind, Int?, Int?)] = [
            (.counting, 5, 5), (.counting, 2, 5), (.dayOff, 0, 5), (.lapsed, 1, 5),
            (.unrecorded, nil, nil),
        ]
        let statuses = kinds.map { kind, count, goal in
            HistoryText.status(HistoryDay(day: past, kind: kind, isToday: false, count: count, goal: goal))
        }
        XCTAssertEqual(statuses, ["Goal met", "3 short", "Day off", "Not counted", "No record"])
        for kind in [HistoryDay.Kind.upcoming, .beforeInstall] {
            XCTAssertNil(HistoryText.status(HistoryDay(day: past, kind: kind, isToday: false, count: nil, goal: nil)))
        }
    }

    func testTheLongestTitleIsTheLongestWeekdayInTheLongestMonth() {
        let title = HistoryText.longestTitle(timeZone: zone, locale: locale)
        XCTAssertTrue(title.hasPrefix("Wednesday, September 2"), title)
    }

    func testADayWithNoGoalCountsCommitsAlone() {
        let day = HistoryDay(day: today, kind: .dayOff, isToday: false, count: 1, goal: nil)
        XCTAssertEqual(HistoryText.unit(day, count: 1), "commit")
        XCTAssertEqual(HistoryText.count(day), "1 commit")
    }

    func testAPastDayOffShowsNoGoal() {
        let day = HistoryDay(day: today, kind: .dayOff, isToday: false, count: 6, goal: 5)
        XCTAssertEqual(HistoryText.unit(day, count: 6), "commits")
        XCTAssertEqual(HistoryText.count(day), "6 commits")
    }

    func testAWeekIsSummarised() throws {
        let start = DayKey(year: 2026, month: 12, day: 7)!
        let days = (0..<7).map { offset -> HistoryDay in
            let key = start.adding(days: offset)!
            let counting = offset < 5
            return HistoryDay(day: key, kind: counting ? .counting : .dayOff, isToday: false,
                              count: offset == 2 ? 1 : 5, goal: 5)
        }
        let summary = HistoryText.weekSummary(HistoryWeek(start: start, days: days), timeZone: zone, locale: locale)
        XCTAssertEqual(summary, "Week of December 7: goal met on 4 of 5 days")
    }

    func testTheDayOffFixtureOpensOnToday() throws {
        let model = AppModel(source: FakeStore(.dayOff, timeZone: zone))
        XCTAssertEqual(model.todayInterval?.day, today)
        XCTAssertEqual(today.weekday, .thursday)
        let kind = try XCTUnwrap(model.todayKind)
        XCTAssertEqual(kind, .dayOff)
        let grid = HistoryGrid(records: model.days, today: today, firstWeekday: .sunday)
        let builder = HistoryDays(records: model.days, today: today, todayCount: 0, goal: model.goal,
                                  todayKind: kind, firstDay: grid.firstDay)
        let selected = try XCTUnwrap(builder.weeks(starting: grid.weekStarts).flatMap(\.days).first(where: \.isToday))
        XCTAssertEqual(HistoryText.status(selected), "Day off")
    }

    func testTheYearFixtureLoadsInPagesOfTwelveWeeks() {
        let model = AppModel(source: FakeStore(.yearOfHistory, timeZone: zone))
        let grid = HistoryGrid(records: model.days, today: today, firstWeekday: .sunday)
        XCTAssertEqual(grid.firstDay.rawValue, "2026-01-01")
        XCTAssertEqual(grid.weekStarts.first?.rawValue, "2025-12-28")
        XCTAssertEqual(grid.weekStarts.count, 51)
        XCTAssertGreaterThan(grid.weekStarts.count, HistoryGrid.pageWeeks)
        XCTAssertFalse(grid.isNew)
    }

    func testTheThreeDayFixtureIsWelcomed() {
        let model = AppModel(source: FakeStore(.threeDays, timeZone: zone))
        let grid = HistoryGrid(records: model.days, today: today, firstWeekday: .sunday)
        XCTAssertEqual(grid.weekStarts.count, 1)
        XCTAssertTrue(grid.isNew)
    }
}
