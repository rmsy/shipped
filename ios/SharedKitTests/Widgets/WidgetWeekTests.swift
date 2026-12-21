// WidgetWeekTests.swift
import XCTest
@testable import SharedKit

final class WidgetWeekTests: XCTestCase {
    /// Thursday, December 17 2026, 2 PM in Chicago. Weekdays count.
    private func thursday() throws -> Date { try Counting.time("2026-12-17T20:00:00Z") }

    private func day(_ raw: String) throws -> DayKey { try Counting.day(raw) }

    /// A day that ended as `kind` with `counted` commits of a goal of 5.
    private func closed(_ raw: String, _ counted: Int, _ kind: DayKind = .counting) throws -> DayRecord {
        DayRecord(day: try day(raw),
                  close: DayClose(goal: 5, counted: counted, kind: kind, closedAt: try Counting.time("2026-12-01T10:00:00Z")))
    }

    /// A day not closed yet, with `count` commits pushed at 1 PM Chicago on it.
    private func open(_ raw: String, _ count: Int) throws -> DayRecord {
        let time = try Counting.time("\(raw)T19:00:00Z")
        return DayRecord(day: try day(raw), commits: try (0..<count).map { try Counting.direct($0 + 1, at: time) })
    }

    private func week(_ days: [DayRecord], markers: SyncedMarkers = SyncedMarkers(), at time: Date? = nil,
                      firstWeekday: Weekday = .monday) throws -> WidgetWeek {
        let input = WidgetInput(settings: try Counting.settings(goal: 5), days: days,
                                lastLock: LockOutcome(reason: .goalNotMet), syncedMarkers: markers)
        let today = try WidgetModel.make(input, at: time ?? thursday(), timeZone: Counting.chicago())
        return try WidgetWeek.make(input, today: today, timeZone: Counting.chicago(), firstWeekday: firstWeekday)
    }

    // MARK: A week with days off

    /// Monday met, Tuesday short, Wednesday taken off, today 3 of 5 so far.
    private func weekWithADayOff() throws -> WidgetWeek {
        try week([try closed("2026-12-14", 5), try closed("2026-12-15", 3), try closed("2026-12-16", 2, .dayOff),
                  try open("2026-12-17", 3)])
    }

    func testAWeekWithADayOff() throws {
        let week = try weekWithADayOff()
        XCTAssertEqual(week.days.map(\.day), try (14...20).map { try day("2026-12-\($0)") })
        XCTAssertEqual(week.days.map(\.kind), [
            .counting(counted: 5, goal: 5), .counting(counted: 3, goal: 5), .dayOff(counted: 2),
            .counting(counted: 3, goal: 5), .upcoming, .upcoming, .upcoming,
        ])
        XCTAssertEqual(week.days.map(\.isToday), [false, false, false, true, false, false, false])
        XCTAssertEqual(week.days.map(\.isGoalMet), [true, false, false, false, false, false, false])
    }

    func testDaysOffAndTodayInProgressAreNotCountingDaysYet() throws {
        let week = try weekWithADayOff()
        XCTAssertEqual(week.countingDaysSoFar, 2, "Monday and Tuesday; not the day off, nor today until it's met")
        XCTAssertEqual(week.metDays, 1)
    }

    func testTodayCountsOnceItsGoalIsMet() throws {
        let week = try week([try closed("2026-12-14", 5), try closed("2026-12-16", 2, .dayOff),
                             try open("2026-12-17", 5)])
        XCTAssertEqual(week.countingDaysSoFar, 2, "Monday and today; Tuesday has no record")
        XCTAssertEqual(week.metDays, 2)
    }

    func testBarsAreAgainstTheTallestDayOrGoal() throws {
        let week = try weekWithADayOff()
        let fractions = week.days.map { week.barFraction($0) }
        XCTAssertEqual(fractions, [1, 0.6, 0.4, 0.6, 0, 0, 0])
    }

    func testABusyDayOffSetsTheScale() throws {
        let week = try week([try closed("2026-12-14", 5), try closed("2026-12-16", 10, .dayOff),
                             try open("2026-12-17", 0)])
        XCTAssertEqual(week.barFraction(week.days[0]), 0.5)
        XCTAssertEqual(week.barFraction(week.days[2]), 1)
        XCTAssertEqual(week.barFraction(week.days[3]), 0)
    }

    func testAnEmptyWeekHasNoBars() throws {
        let week = try week([try open("2026-12-14", 0)])
        XCTAssertTrue(week.days.allSatisfy { week.barFraction($0) == 0 })
    }

    func testALapsedDayKeepsItsCount() throws {
        let week = try week([try closed("2026-12-15", 4, .lapsed), try open("2026-12-17", 0)])
        XCTAssertEqual(week.days[1].kind, .lapsed(counted: 4))
        XCTAssertFalse(week.days[1].isGoalMet)
        XCTAssertEqual(week.countingDaysSoFar, 0)
    }

    // MARK: Days with no record, or not closed

    func testDaysWithNoRecordAreUnrecorded() throws {
        let week = try week([try open("2026-12-16", 1)])
        XCTAssertEqual(Array(week.days.map(\.kind).prefix(4)), [
            .unrecorded, .unrecorded, .counting(counted: 1, goal: 5), .counting(counted: 0, goal: 5),
        ])
        XCTAssertNil(week.days[0].counted)
        XCTAssertEqual(week.barFraction(week.days[0]), 0)
        XCTAssertEqual(week.countingDaysSoFar, 1, "a day with no record isn't counted as missed, as on History")
    }

    func testWithNoRecordsAtAllOnlyTodayShows() throws {
        let week = try week([])
        XCTAssertEqual(Array(week.days.map(\.kind).prefix(4)), [
            .unrecorded, .unrecorded, .unrecorded, .counting(counted: 0, goal: 5),
        ])
    }

    func testAPastDayNotClosedYetClosesAsTheDayEndWill() throws {
        // Tuesday's record was never closed, and has two commits.
        let week = try week([try closed("2026-12-14", 5), try open("2026-12-15", 2), try open("2026-12-17", 0)])
        XCTAssertEqual(week.days[1].kind, .counting(counted: 2, goal: 5))
        XCTAssertEqual(week.days[2].kind, .unrecorded, "Wednesday had no record")
    }

    func testAPastDayOffNotClosedYetClosesAsADayOff() throws {
        // Monday the 21st; the week starts on Sunday the 20th, never closed.
        let monday = try Counting.time("2026-12-21T20:00:00Z")
        let week = try week([try open("2026-12-20", 2)], at: monday, firstWeekday: .sunday)
        XCTAssertEqual(week.days[0].kind, .dayOff(counted: 2))
        XCTAssertTrue(week.days[1].isToday)
    }

    func testStartingFreshLeavesEarlierDaysOut() throws {
        let days = [try closed("2026-12-14", 5), try open("2026-12-15", 5), try closed("2026-12-16", 5),
                    try open("2026-12-17", 3)]
        let markers = SyncedMarkers(startFresh: Counting.stamped(try day("2026-12-16")))
        let week = try week(days, markers: markers)
        XCTAssertEqual(Array(week.days.map(\.kind).prefix(4)), [
            .unrecorded, .unrecorded, .counting(counted: 5, goal: 5), .counting(counted: 3, goal: 5),
        ])
        XCTAssertEqual(week.metDays, 1)
        XCTAssertEqual(week.countingDaysSoFar, 1)
    }

    func testTodayFollowsTheModel() throws {
        let input = WidgetInput(settings: try Counting.settings(goal: 5), days: [try open("2026-12-17", 3)],
                                lastLock: LockOutcome(reason: .goalNotMet))
        let today = try WidgetModel.make(input, at: try thursday(), timeZone: Counting.chicago())
        var raised = today
        raised.state = .counting(counted: 3, goal: 8)
        let week = try WidgetWeek.make(input, today: raised, timeZone: Counting.chicago(), firstWeekday: .monday)
        XCTAssertEqual(week.days[3].kind, .counting(counted: 3, goal: 8))
    }

    func testTodayOnADayOff() throws {
        // Saturday, 2 PM in Chicago.
        let saturday = try Counting.time("2026-12-19T20:00:00Z")
        let week = try week([try closed("2026-12-18", 5), try open("2026-12-19", 1)], at: saturday)
        XCTAssertEqual(week.days[5].kind, .dayOff(counted: 1))
        XCTAssertTrue(week.days[5].isToday)
        XCTAssertEqual(week.days[6].kind, .upcoming)
    }

    // MARK: Where the week starts

    func testAWeekCanStartOnSunday() throws {
        let week = try week([try closed("2026-12-14", 5), try open("2026-12-17", 3)], firstWeekday: .sunday)
        XCTAssertEqual(week.days.first?.day, try day("2026-12-13"))
        XCTAssertEqual(week.days.last?.day, try day("2026-12-19"))
        XCTAssertEqual(week.days[0].kind, .unrecorded)
        XCTAssertEqual(week.days[4].isToday, true)
    }

    func testOnTheFirstWeekdayTheWeekStartsToday() throws {
        let monday = try Counting.time("2026-12-14T20:00:00Z")
        let week = try week([try open("2026-12-14", 1)], at: monday)
        XCTAssertEqual(week.days.first?.day, try day("2026-12-14"))
        XCTAssertEqual(week.days.first?.isToday, true)
        XCTAssertEqual(week.days.last?.kind, .upcoming)
    }

    func testTheWeekFollowsTheDayEndNotMidnight() throws {
        // Friday at 2 AM in Chicago is still Thursday: the day ends at 4 AM.
        let early = try Counting.time("2026-12-18T08:00:00Z")
        let week = try week([try open("2026-12-17", 3)], at: early)
        XCTAssertEqual(week.days[3].isToday, true)
        XCTAssertEqual(week.days[3].kind, .counting(counted: 3, goal: 5))
    }

    func testAfterTodayEndsItIsAPastDay() throws {
        // When Thursday ends, the timeline's next entry: Friday at 4 AM.
        let friday = try Counting.time("2026-12-18T10:00:00Z")
        let week = try week([try open("2026-12-17", 3)], at: friday)
        XCTAssertEqual(week.days[3].kind, .counting(counted: 3, goal: 5))
        XCTAssertFalse(week.days[3].isToday)
        XCTAssertTrue(week.days[4].isToday)
        XCTAssertEqual(week.countingDaysSoFar, 1)
    }

    func testAWeekAcrossTheYearEnd() throws {
        // Thursday, December 31 2026; the week starts Monday the 28th.
        let newYearsEve = try Counting.time("2026-12-31T20:00:00Z")
        let week = try week([try open("2026-12-28", 1)], at: newYearsEve)
        XCTAssertEqual(week.days.map(\.day.rawValue), [
            "2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03",
        ])
    }
}
