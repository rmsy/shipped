// StreaksTests.swift
import XCTest
@testable import SharedKit

final class StreaksTests: XCTestCase {
    private let everyDay = CountingDays(Set(Weekday.allCases)) ?? .weekdays
    private let closedAt = Date(timeIntervalSince1970: 1_797_350_531)
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    // MARK: Building days

    /// One day's state, as a letter:
    /// `M` met, `x` missed (counting, short of the goal), `o` day off,
    /// `l` lapsed, `-` no record, `u` never closed but the goal was met,
    /// `n` never closed and not met.
    private func days(from start: String, _ codes: String, goal: Int = 3) throws -> [DayRecord] {
        var records: [DayRecord] = []
        for (offset, code) in codes.enumerated() {
            let day = try key(start, plus: offset)
            switch code {
            case "M": records.append(closed(day, goal: goal, counted: goal))
            case "x": records.append(closed(day, goal: goal, counted: goal - 1))
            case "o": records.append(closed(day, goal: goal, counted: 0, kind: .dayOff))
            case "l": records.append(closed(day, goal: goal, counted: 0, kind: .lapsed))
            case "u": records.append(DayRecord(day: day, goalMetAt: closedAt))
            case "n": records.append(DayRecord(day: day))
            case "-": break
            default: XCTFail("unknown day code \(code)")
            }
        }
        return records
    }

    private func closed(_ day: DayKey, goal: Int, counted: Int, kind: DayKind = .counting) -> DayRecord {
        DayRecord(day: day, goalMetAt: kind == .counting && counted >= goal ? closedAt : nil,
                  close: DayClose(goal: goal, counted: counted, kind: kind, closedAt: closedAt))
    }

    private func key(_ raw: String, plus offset: Int = 0) throws -> DayKey {
        let start = try XCTUnwrap(DayKey(rawValue: raw))
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: start.year, month: start.month, day: start.day)))
        let moved = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: date))
        let parts = calendar.dateComponents([.year, .month, .day], from: moved)
        return try XCTUnwrap(DayKey(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0))
    }

    private func streak(_ first: String, _ last: String, _ length: Int) throws -> Streak {
        Streak(first: try key(first), last: try key(last), length: length)
    }

    private func ended(_ first: String, _ last: String, _ length: Int, by day: String) throws -> EndedStreak {
        EndedStreak(streak: try streak(first, last, length), endedBy: try key(day))
    }

    private func summary(_ days: [DayRecord], today: String, todayMet: Bool = false,
                         countingDays: CountingDays = .weekdays, endedSeen: String? = nil) throws -> StreakSummary {
        Streaks.summary(days: days, today: try key(today), todayMet: todayMet,
                        countingDays: countingDays,
                        endedSeen: try endedSeen.map { try key($0) })
    }

    // MARK: Current streak

    func testDaysOffNeitherAddNorBreak() throws {
        // Thursday, Friday, Saturday and Sunday off, Monday; today is Tuesday.
        let records = try days(from: "2026-12-10", "MMooM")
        let result = try summary(records, today: "2026-12-15")
        XCTAssertEqual(result.current, try streak("2026-12-10", "2026-12-14", 3))
    }

    func testALapsedWeekInsideAStreakIsSkipped() throws {
        let records = try days(from: "2026-12-01", "MM" + String(repeating: "l", count: 7) + "M")
        let result = try summary(records, today: "2026-12-11", countingDays: everyDay)
        XCTAssertEqual(result.current, try streak("2026-12-01", "2026-12-10", 3))
    }

    func testAMissedCountingDayEndsIt() throws {
        let records = try days(from: "2026-12-07", "MMxM")
        let result = try summary(records, today: "2026-12-11")
        XCTAssertEqual(result.current, try streak("2026-12-10", "2026-12-10", 1))
        XCTAssertEqual(result.longest, try streak("2026-12-07", "2026-12-08", 2))
    }

    func testAPassDoesNotProtectTheStreak() throws {
        // Wednesday: the emergency pass opened the apps, but only 1 of 3
        // commits landed. The pass never touches the day's record, so the
        // day closes as a missed counting day.
        var records = try days(from: "2026-12-07", "MM")
        records.append(DayRecord(day: try key("2026-12-09"),
                                 close: DayClose(goal: 3, counted: 1, kind: .counting, closedAt: closedAt)))
        let result = try summary(records, today: "2026-12-10")
        XCTAssertNil(result.current)
        XCTAssertEqual(result.ended, try ended("2026-12-07", "2026-12-08", 2, by: "2026-12-09"))
    }

    func testTodayOpenAndNotMetDoesNotBreakIt() throws {
        let records = try days(from: "2026-12-07", "MM")
        let result = try summary(records, today: "2026-12-09", todayMet: false)
        XCTAssertEqual(result.current, try streak("2026-12-07", "2026-12-08", 2))
        XCTAssertNil(result.ended)
    }

    func testTodayMetAddsToIt() throws {
        let records = try days(from: "2026-12-07", "MM")
        let result = try summary(records, today: "2026-12-09", todayMet: true)
        XCTAssertEqual(result.current, try streak("2026-12-07", "2026-12-09", 3))
        XCTAssertEqual(result.longest, result.current)
    }

    func testTodayMetOnADayOffDoesNotAdd() throws {
        // Friday met; today is Saturday, a day off.
        let records = try days(from: "2026-12-11", "M")
        let result = try summary(records, today: "2026-12-12", todayMet: true)
        XCTAssertEqual(result.current, try streak("2026-12-11", "2026-12-11", 1))
    }

    func testTodayAloneOnTheFirstDay() throws {
        XCTAssertNil(try summary([], today: "2026-12-14").current)
        XCTAssertEqual(try summary([], today: "2026-12-14", todayMet: true).current,
                       try streak("2026-12-14", "2026-12-14", 1))
        // Today's own record is read through `todayMet`, never through a close.
        let today = closed(try key("2026-12-14"), goal: 3, counted: 0)
        XCTAssertEqual(try summary([today], today: "2026-12-14", todayMet: true).current,
                       try streak("2026-12-14", "2026-12-14", 1))
    }

    func testEachDayIsJudgedByItsOwnGoal() throws {
        let records = [
            closed(try key("2026-12-07"), goal: 3, counted: 3),
            // Raised to 5 the next day: 4 is not enough.
            closed(try key("2026-12-08"), goal: 5, counted: 4),
            // Lowered to 2: 2 is enough, and the old goal doesn't matter.
            closed(try key("2026-12-09"), goal: 2, counted: 2),
            closed(try key("2026-12-10"), goal: 5, counted: 6),
        ]
        let result = try summary(records, today: "2026-12-11")
        XCTAssertEqual(result.current, try streak("2026-12-09", "2026-12-10", 2))
    }

    // MARK: Days with no record

    func testAMissingCountingDayIsMissed() throws {
        let records = try days(from: "2026-12-07", "MM-M")
        let result = try summary(records, today: "2026-12-11")
        XCTAssertEqual(result.current, try streak("2026-12-10", "2026-12-10", 1))
    }

    func testAMissingDayOffIsSkipped() throws {
        // Friday met, no records for the weekend, Monday met.
        let records = try days(from: "2026-12-11", "M--M")
        let result = try summary(records, today: "2026-12-15")
        XCTAssertEqual(result.current, try streak("2026-12-11", "2026-12-14", 2))
    }

    func testDaysBeforeTheFirstRecordDoNotExist() throws {
        // Installed on Wednesday: Monday and Tuesday were never recorded.
        let records = try days(from: "2026-12-09", "MM")
        let result = try summary(records, today: "2026-12-11")
        XCTAssertEqual(result.current, try streak("2026-12-09", "2026-12-10", 2))
        XCTAssertNil(result.ended)
    }

    func testMissingDaysUpToTodayAreMissed() throws {
        // Met Monday, then nothing recorded Tuesday to Thursday.
        let records = try days(from: "2026-12-07", "M")
        let result = try summary(records, today: "2026-12-11")
        XCTAssertNil(result.current)
        XCTAssertEqual(result.ended, try ended("2026-12-07", "2026-12-07", 1, by: "2026-12-08"))
    }

    func testADayThatNeverClosedIsJudgedByWhetherTheGoalWasMet() throws {
        let met = try days(from: "2026-12-07", "MuM")
        XCTAssertEqual(try summary(met, today: "2026-12-10").current, try streak("2026-12-07", "2026-12-09", 3))
        let notMet = try days(from: "2026-12-07", "MnM")
        XCTAssertEqual(try summary(notMet, today: "2026-12-10").current, try streak("2026-12-09", "2026-12-09", 1))
        // On a day off, an unclosed record neither adds nor breaks.
        let weekend = try days(from: "2026-12-11", "MunM")
        XCTAssertEqual(try summary(weekend, today: "2026-12-15").current, try streak("2026-12-11", "2026-12-14", 2))
    }

    // MARK: Longest streak

    func testLongestKeepsItsFirstAndLastDay() throws {
        let records = try days(from: "2026-12-01", "MMMMxMM", goal: 2)
        let result = try summary(records, today: "2026-12-08", countingDays: everyDay)
        XCTAssertEqual(result.longest, try streak("2026-12-01", "2026-12-04", 4))
        XCTAssertEqual(result.current, try streak("2026-12-06", "2026-12-07", 2))
    }

    func testLongestTieGoesToTheMostRecent() throws {
        let records = try days(from: "2026-12-01", "MMxMM")
        let result = try summary(records, today: "2026-12-06", countingDays: everyDay)
        XCTAssertEqual(result.longest, try streak("2026-12-04", "2026-12-05", 2))
        XCTAssertEqual(result.longest, result.current)
    }

    func testLongestCountsToday() throws {
        let records = try days(from: "2026-12-01", "MMxMM")
        let result = try summary(records, today: "2026-12-06", todayMet: true, countingDays: everyDay)
        XCTAssertEqual(result.longest, try streak("2026-12-04", "2026-12-06", 3))
    }

    func testNoMetDayMeansNoStreak() throws {
        let result = try summary(try days(from: "2026-12-07", "xxo"), today: "2026-12-10")
        XCTAssertEqual(result, StreakSummary())
    }

    // MARK: Streak ended

    func testYesterdaysMissEndsTheStreakOnce() throws {
        let records = try days(from: "2026-12-07", "MMMx")
        let end = try ended("2026-12-07", "2026-12-09", 3, by: "2026-12-10")
        XCTAssertEqual(try summary(records, today: "2026-12-11").ended, end)
        // Once seen, it is not shown again.
        XCTAssertNil(try summary(records, today: "2026-12-11", endedSeen: "2026-12-09").ended)
        // An older streak's mark doesn't hide this one.
        XCTAssertEqual(try summary(records, today: "2026-12-11", endedSeen: "2026-12-01").ended, end)
        // Meeting today's goal doesn't hide it: it has still not been seen.
        XCTAssertEqual(try summary(records, today: "2026-12-11", todayMet: true).ended, end)
    }

    func testAStreakEndedBeforeTheWeekendStillShows() throws {
        // Missed Friday; today is Sunday.
        let records = try days(from: "2026-12-09", "MMxo")
        XCTAssertEqual(try summary(records, today: "2026-12-13").ended,
                       try ended("2026-12-09", "2026-12-10", 2, by: "2026-12-11"))
    }

    func testTwoMissesStillShowTheStreakThatEnded() throws {
        let records = try days(from: "2026-12-07", "MMxx")
        // The first miss ended it, not the latest.
        XCTAssertEqual(try summary(records, today: "2026-12-11").ended,
                       try ended("2026-12-07", "2026-12-08", 2, by: "2026-12-09"))
    }

    func testAMetDaySinceMeansNothingEnded() throws {
        let records = try days(from: "2026-12-07", "MMxM")
        XCTAssertNil(try summary(records, today: "2026-12-11").ended)
    }

    func testTheDayThatEndedItIsJudgedByItsOwnClose() throws {
        // Friday met, the weekend closed as days off, Monday missed. Since
        // then every day counts: the weekend still didn't, so Monday ended it.
        let records = try days(from: "2026-12-11", "Moox")
        let result = try summary(records, today: "2026-12-16", countingDays: everyDay)
        XCTAssertEqual(result.ended, try ended("2026-12-11", "2026-12-11", 1, by: "2026-12-14"))
    }

    func testAMissOnADayThatNoLongerCountsStillNamesIt() throws {
        // Every day counted: Friday met, Saturday missed. Weekdays only
        // count now, but Saturday closed as counting, so it ended the streak.
        let records = try days(from: "2026-12-11", "Mx")
        let result = try summary(records, today: "2026-12-15")
        XCTAssertEqual(result.ended, try ended("2026-12-11", "2026-12-11", 1, by: "2026-12-12"))
    }

    func testAnUnrecordedDayEndsItOnTheFirstDayThatCountsNow() throws {
        // Friday met, then nothing recorded: the weekend doesn't count, so
        // Monday ended it.
        let records = try days(from: "2026-12-11", "M")
        let result = try summary(records, today: "2026-12-16")
        XCTAssertEqual(result.ended, try ended("2026-12-11", "2026-12-11", 1, by: "2026-12-14"))
    }

    // MARK: Input

    func testOrderDoesNotMatterAndLaterRecordsAreIgnored() throws {
        var records = try days(from: "2026-12-07", "MMMM")
        records.reverse()
        // A record dated after today (the phone moved time zones back).
        records.append(closed(try key("2026-12-12"), goal: 3, counted: 0))
        let result = try summary(records, today: "2026-12-11")
        XCTAssertEqual(result.current, try streak("2026-12-07", "2026-12-10", 4))
    }

    func testADuplicateDayPrefersTheClosedRecord() throws {
        var records = try days(from: "2026-12-07", "MM")
        let closedCopy = records[1]
        records[1] = DayRecord(day: closedCopy.day)
        records.append(closedCopy)
        records.append(DayRecord(day: closedCopy.day))
        let result = try summary(records, today: "2026-12-09")
        XCTAssertEqual(result.current, try streak("2026-12-07", "2026-12-08", 2))
    }

    func testAStrayOldRecordCostsNothing() throws {
        // A record from year 1 (a sync glitch, say): the days are walked by
        // record, not by calendar day, and the gap after it is one miss.
        var records = try days(from: "2026-12-07", "MMMM")
        records.append(closed(try key("0001-01-01"), goal: 3, counted: 3))
        let result = try summary(records, today: "2026-12-11")
        XCTAssertEqual(result.current, try streak("2026-12-07", "2026-12-10", 4))
        XCTAssertEqual(result.longest, result.current)
        XCTAssertNil(result.ended)
    }

    // MARK: Milestones

    func testMilestones() {
        XCTAssertEqual(Streaks.milestones, [7, 30, 100, 365])
        XCTAssertEqual(Streaks.reachedMilestones(0), [])
        XCTAssertEqual(Streaks.nextMilestone(after: 0), 7)
        XCTAssertEqual(Streaks.reachedMilestones(7), [7])
        XCTAssertEqual(Streaks.nextMilestone(after: 7), 30)
        XCTAssertEqual(Streaks.reachedMilestones(120), [7, 30, 100])
        XCTAssertEqual(Streaks.nextMilestone(after: 120), 365)
        XCTAssertEqual(Streaks.reachedMilestones(400), [7, 30, 100, 365])
        XCTAssertNil(Streaks.nextMilestone(after: 365))
    }

    // MARK: Speed

    func testAYearComputesInUnderFiveMilliseconds() throws {
        let pattern = "MMMMMoo"
        let codes = String(repeating: pattern, count: 53).prefix(366)
        let records = try days(from: "2025-12-15", String(codes))
        let today = try key("2025-12-15", plus: 366)
        var best = Double.infinity
        for _ in 0..<5 {
            let start = DispatchTime.now().uptimeNanoseconds
            _ = Streaks.summary(days: records, today: today, todayMet: true, countingDays: .weekdays)
            best = min(best, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        XCTAssertLessThan(best, 5, "a year of days took \(best) ms")
    }
}
