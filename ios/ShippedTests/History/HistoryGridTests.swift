// HistoryGridTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// History's weeks and days, worked out from day records.
final class HistoryGridTests: XCTestCase {
    private let today = DayKey(year: 2026, month: 12, day: 17)! // A Thursday.

    // MARK: Weeks

    func testWeeksStartOnTheLocalesFirstWeekday() throws {
        let records = (0...20).map { record(daysAgo: $0, count: 5) }
        let expected = ["en_US": "2026-12-13", "en_GB": "2026-12-14", "de_DE": "2026-12-14"]
        for (identifier, start) in expected {
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = Locale(identifier: identifier)
            let firstWeekday = try XCTUnwrap(Weekday(calendarWeekday: calendar.firstWeekday))
            let grid = HistoryGrid(records: records, today: today, firstWeekday: firstWeekday)
            XCTAssertEqual(grid.weekStarts.last?.rawValue, start, identifier)
            XCTAssertEqual(grid.weekStarts[0].weekday, firstWeekday, identifier)
        }
    }

    func testAYearOfHistoryIsFiftyThreeWeeksBackToTheFirstRecord() {
        let records = (0...365).map { record(daysAgo: $0, count: 5) }
        let grid = HistoryGrid(records: records, today: today, firstWeekday: .monday)
        XCTAssertEqual(grid.weekStarts.count, 53)
        XCTAssertEqual(grid.weekStarts.first?.rawValue, "2025-12-15")
        XCTAssertEqual(grid.weekStarts.last?.rawValue, "2026-12-14")
        XCTAssertEqual(grid.firstDay.rawValue, "2025-12-17")
        XCTAssertFalse(grid.isNew)
    }

    func testANewUserHasOneWeekAndIsWelcomed() {
        let grid = HistoryGrid(records: [DayRecord(day: today)], today: today, firstWeekday: .monday)
        XCTAssertEqual(grid.weekStarts.map(\.rawValue), ["2026-12-14"])
        XCTAssertTrue(grid.isNew)

        let threeDays = HistoryGrid(records: (0...2).map { record(daysAgo: $0, count: 5) }, today: today,
                                    firstWeekday: .monday)
        XCTAssertEqual(threeDays.weekStarts.count, 1)
        XCTAssertTrue(threeDays.isNew)

        let aWeek = HistoryGrid(records: (0...7).map { record(daysAgo: $0, count: 5) }, today: today,
                                firstWeekday: .monday)
        XCTAssertFalse(aWeek.isNew)
    }

    func testNoRecordsStartsToday() {
        let grid = HistoryGrid(records: [], today: today, firstWeekday: .sunday)
        XCTAssertEqual(grid.firstDay, today)
        XCTAssertEqual(grid.weekStarts.map(\.rawValue), ["2026-12-13"])
    }

    // MARK: Days

    func testEachKindOfDayIsToldApart() throws {
        let records = [
            record(daysAgo: 10, count: 9),
            record(daysAgo: 9, count: 2),
            record(daysAgo: 8, count: 0, kind: .dayOff),
            record(daysAgo: 7, count: 6, kind: .dayOff),
            record(daysAgo: 6, count: 1, kind: .lapsed),
            DayRecord(day: key(daysAgo: 5)),
            record(daysAgo: 4, count: 5),
        ]
        // Weeks from Sunday, so the first record's week starts the day before it.
        let days = try allDays(records: records, todayCount: 3, firstWeekday: .sunday)

        XCTAssertEqual(try day(days, 11).kind, .beforeInstall)
        XCTAssertNil(try day(days, 11).level)
        XCTAssertFalse(try day(days, 11).isSelectable, "Nothing to select before setup")

        let met = try day(days, 10)
        XCTAssertEqual(met.kind, .counting)
        XCTAssertTrue(met.isGoalMet)
        XCTAssertEqual(met.level, .high)
        XCTAssertEqual(try day(days, 4).level, .met)

        let missed = try day(days, 9)
        XCTAssertFalse(missed.isGoalMet)
        XCTAssertEqual(missed.shortBy, 3)
        XCTAssertEqual(missed.level, .low)

        XCTAssertEqual(try day(days, 8).kind, .dayOff)
        XCTAssertEqual(try day(days, 8).level, .empty)
        let busyDayOff = try day(days, 7)
        XCTAssertEqual(busyDayOff.kind, .dayOff)
        XCTAssertFalse(busyDayOff.isGoalMet)
        XCTAssertEqual(busyDayOff.level, .met, "A day off keeps its true shade")
        XCTAssertEqual(busyDayOff.cellKind, .dayOff)
        XCTAssertNil(busyDayOff.countingGoal, "A day off wasn't held to a goal")

        let lapsed = try day(days, 6)
        XCTAssertEqual(lapsed.kind, .lapsed)
        XCTAssertEqual(lapsed.level, .low)
        XCTAssertEqual(lapsed.cellKind, .lapsed)
        XCTAssertEqual(try day(days, 5).kind, .unrecorded)
        XCTAssertEqual(try day(days, 5).level, .empty)

        let now = try day(days, 0)
        XCTAssertTrue(now.isToday)
        XCTAssertEqual(now.kind, .counting)
        XCTAssertEqual(now.count, 3)
        XCTAssertEqual(now.goal, 5)
        XCTAssertEqual(now.shortBy, 2)
        XCTAssertEqual(now.cellKind, .counting)

        let upcoming = try XCTUnwrap(days.first { $0.day > today })
        XCTAssertEqual(upcoming.kind, .upcoming)
        XCTAssertFalse(upcoming.isSelectable)
        XCTAssertNil(upcoming.level)
        XCTAssertNil(upcoming.cellKind)
    }

    func testDaysHiddenByStartingFreshCantBeSelected() throws {
        // Started fresh on Tuesday: the days before it aren't in the records.
        var markers = SyncedMarkers()
        markers.startFresh = StartFresh.marker(from: key(daysAgo: 2), at: Date(timeIntervalSince1970: 0))
        let records = StartFresh.visible((0...20).map { record(daysAgo: $0, count: 5) }, markers: markers)
        let days = try allDays(records: records, todayCount: 0, firstWeekday: .sunday)
        XCTAssertEqual(days.filter(\.isSelectable).map(\.day), [key(daysAgo: 2), key(daysAgo: 1), today])
    }

    func testTheWidestDaysAreAsWideAsAnyDay() {
        let records = [record(daysAgo: 1, count: 104), record(daysAgo: 2, count: 3, goal: 12)]
        let widest = HistoryDays(records: records, today: today, todayCount: 0, goal: 5, todayKind: .counting,
                                 firstDay: key(daysAgo: 2)).widestDays
        XCTAssertEqual(widest.compactMap(\.count).max(), 888)
        XCTAssertEqual(widest.compactMap(\.countingGoal).max(), 88)
        XCTAssertEqual(widest.compactMap(\.shortBy).max(), 44)
    }

    func testTodayOnADayOff() throws {
        let days = try allDays(records: [record(daysAgo: 1, count: 5)], todayCount: 0, todayKind: .dayOff,
                               firstWeekday: .monday)
        let now = try day(days, 0)
        XCTAssertEqual(now.kind, .dayOff)
        XCTAssertNil(now.countingGoal)
        XCTAssertTrue(now.isSelectable)
    }

    func testTodayBeforeItsCountIsKnown() throws {
        let days = try allDays(records: [record(daysAgo: 1, count: 5)], todayCount: nil, firstWeekday: .monday)
        let now = try day(days, 0)
        XCTAssertNil(now.count)
        XCTAssertNil(now.shortBy)
        XCTAssertEqual(now.level, .empty)
    }

    func testAPastDayUsesItsOwnGoal() throws {
        let days = try allDays(records: [record(daysAgo: 1, count: 3, goal: 3)], todayCount: 0,
                               firstWeekday: .monday)
        XCTAssertTrue(try day(days, 1).isGoalMet)
        XCTAssertEqual(try day(days, 1).goal, 3)
        XCTAssertEqual(try day(days, 0).goal, 5)
    }

    func testAWeekCountsItsEndedCountingDays() throws {
        // This week: Monday met, Tuesday missed, Wednesday met, today not yet.
        let records = [
            record(daysAgo: 3, count: 5),
            record(daysAgo: 2, count: 1),
            record(daysAgo: 1, count: 7),
        ]
        let grid = HistoryGrid(records: records, today: today, firstWeekday: .monday)
        let builder = HistoryDays(records: records, today: today, todayCount: 2, goal: 5, todayKind: .counting,
                                  firstDay: grid.firstDay)
        let week = try XCTUnwrap(builder.weeks(starting: grid.weekStarts).last)
        XCTAssertEqual(week.days.count, 7)
        XCTAssertEqual(week.countingDays.count, 3, "Today counts once it is met, not before")
        XCTAssertEqual(week.metDays, 2)

        let metToday = HistoryDays(records: records, today: today, todayCount: 5, goal: 5, todayKind: .counting,
                                   firstDay: grid.firstDay)
        let after = try XCTUnwrap(metToday.weeks(starting: grid.weekStarts).last)
        XCTAssertEqual(after.countingDays.count, 4)
        XCTAssertEqual(after.metDays, 3)
    }

    // MARK: Layout and lens

    func testTheGridRunsFromMarginToMarginOnEveryPhone() {
        for phone: CGFloat in [375, 390, 393, 402, 430, 440] {
            let width = phone - Spacing.screen * 2
            let layout = HistoryLayout(width: width)
            XCTAssertEqual(layout.side * 7 + layout.columnSpacing * 6, width, accuracy: 0.001, "\(phone)")
            XCTAssertGreaterThanOrEqual(layout.columnPitch, Size.minimumHitTarget, "\(phone)")
            XCTAssertGreaterThanOrEqual(layout.rowPitch, Size.minimumHitTarget, "\(phone)")
            XCTAssertEqual(layout.columnSpacing / layout.side, HistoryLayout.board.columnSpacing / 42,
                           accuracy: 0.001, "\(phone)")
        }
        XCTAssertEqual(HistoryLayout.board.side, 42, accuracy: 0.001)
        XCTAssertEqual(HistoryLayout.board.rowSpacing, 6, accuracy: 0.001)
    }

    func testTheGridStopsGrowingOnAnIPad() {
        XCTAssertEqual(HistoryLayout(width: 772), HistoryLayout(width: HistoryLayout.maximumWidth))
        XCTAssertEqual(HistoryLayout(width: 0).cell(at: CGPoint(x: 50, y: 50), rows: 12).column, 0)
    }

    func testAPointPicksTheNearestCell() {
        for phone: CGFloat in [375, 393, 430] {
            let layout = HistoryLayout(width: phone - Spacing.screen * 2)
            for (row, column) in [(0, 0), (2, 3), (11, 6)] {
                let centre = CGPoint(x: CGFloat(column) * layout.columnPitch + layout.side / 2,
                                     y: CGFloat(row) * layout.rowPitch + layout.side / 2)
                XCTAssertTrue(layout.cell(at: centre, rows: 12) == (row, column), "\(phone)")
            }
            XCTAssertTrue(layout.cell(at: CGPoint(x: -50, y: -50), rows: 12) == (0, 0))
            XCTAssertTrue(layout.cell(at: CGPoint(x: 900, y: 9000), rows: 12) == (11, 6))
        }
    }

    func testTheLensGrowsTheCentreMostAndFadesOut() {
        let centre = CGPoint(x: 3, y: 5)
        XCTAssertEqual(HistoryLayout.scale(row: 5, column: 3, centre: centre), 1.42, accuracy: 0.001)
        let neighbour = HistoryLayout.scale(row: 5, column: 4, centre: centre)
        XCTAssertGreaterThan(neighbour, 1.1)
        XCTAssertLessThan(neighbour, 1.42)
        XCTAssertEqual(HistoryLayout.scale(row: 0, column: 0, centre: centre), 1, accuracy: 0.001)
    }

    // MARK: Helpers

    private func key(daysAgo: Int) -> DayKey {
        today.adding(days: -daysAgo)!
    }

    private func record(daysAgo: Int, count: Int, goal: Int = 5, kind: DayKind = .counting) -> DayRecord {
        let day = key(daysAgo: daysAgo)
        guard daysAgo > 0 else { return DayRecord(day: day) }
        let closedAt = day.noon(in: .gmt).addingTimeInterval(16 * 3600)
        return DayRecord(day: day, close: DayClose(goal: goal, counted: count, kind: kind, closedAt: closedAt))
    }

    private func allDays(records: [DayRecord], todayCount: Int?, todayKind: DayKind = .counting,
                         firstWeekday: Weekday) throws -> [HistoryDay] {
        let grid = HistoryGrid(records: records, today: today, firstWeekday: firstWeekday)
        let builder = HistoryDays(records: records, today: today, todayCount: todayCount, goal: 5,
                                  todayKind: todayKind, firstDay: grid.firstDay)
        let weeks = builder.weeks(starting: grid.weekStarts)
        XCTAssertEqual(weeks.map(\.start), grid.weekStarts)
        XCTAssertTrue(weeks.allSatisfy { $0.days.count == 7 })
        return weeks.flatMap(\.days)
    }

    private func day(_ days: [HistoryDay], _ daysAgo: Int) throws -> HistoryDay {
        try XCTUnwrap(days.first { $0.day == key(daysAgo: daysAgo) }, "\(daysAgo) days ago")
    }
}
