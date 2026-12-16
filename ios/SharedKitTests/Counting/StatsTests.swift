// StatsTests.swift
import XCTest
@testable import SharedKit

/// Fixture days are named by how many days before today they are. Today is
/// Wednesday, December 16, 2026.
final class StatsTests: XCTestCase {
    private struct NoTrend: Error {}

    private let today = DayKey(year: 2026, month: 12, day: 16)!
    private let chicago = TimeZone(identifier: "America/Chicago") ?? .current

    // MARK: - Fixtures

    private func shifted(_ day: DayKey, by days: Int) -> DayKey? {
        StatsCalendar.key(StatsCalendar.number(day) + days)
    }

    private func ago(_ days: Int) throws -> DayKey {
        try XCTUnwrap(shifted(today, by: -days))
    }

    private func key(_ raw: String) throws -> DayKey {
        try XCTUnwrap(DayKey(rawValue: raw))
    }

    private func closed(_ day: DayKey, _ counted: Int, goal: Int = 5, kind: DayKind = .counting,
                        metAt: Date? = nil, commits: [CommitRecord] = []) -> DayRecord {
        DayRecord(day: day, commits: commits, goalMetAt: metAt,
                  close: DayClose(goal: goal, counted: counted, kind: kind, closedAt: Date(timeIntervalSince1970: 0)))
    }

    /// Closed days from `count` days ago through yesterday; `counted` and
    /// `kind` take how many days ago each day is.
    private func history(_ count: Int, kind: (Int) -> DayKind = { _ in .counting },
                         counted: (Int) -> Int) throws -> [DayRecord] {
        guard count > 0 else { return [] }
        return try (1...count).reversed().map { back in
            closed(try ago(back), counted(back), kind: kind(back))
        }
    }

    /// Monday to Friday count; weekends are days off.
    private func weekdaysOnly(_ back: Int) -> DayKind {
        guard let day = shifted(today, by: -back) else { return .counting }
        return [.saturday, .sunday].contains(StatsCalendar.weekday(day)) ? .dayOff : .counting
    }

    private func commit(_ number: Int, _ repo: String, weight: Int = 1) throws -> CommitRecord {
        let hex = String(number, radix: 16)
        let id = try XCTUnwrap(CommitID(rawValue: String(repeating: "0", count: 12 - hex.count) + hex))
        return CommitRecord(id: id, repo: repo, branch: "main", defaultBranch: "main", accounts: [406_387],
                            receivedAt: Date(timeIntervalSince1970: 0), weight: weight)
    }

    /// A time on a day in Chicago.
    private func time(_ day: DayKey, _ hour: Int, _ minute: Int, nextMorning: Bool = false) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = chicago
        let date = try XCTUnwrap(shifted(day, by: nextMorning ? 1 : 0))
        return try XCTUnwrap(calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day,
                                                                hour: hour, minute: minute)))
    }

    private func trend(_ result: Stats.TrendResult, file: StaticString = #filePath,
                       line: UInt = #line) throws -> Stats.Trend {
        guard case .trend(let trend) = result else {
            XCTFail("expected a trend, got \(result)", file: file, line: line)
            throw NoTrend()
        }
        return trend
    }

    // MARK: - Calendar

    func testDayNumbersAndWeekdays() throws {
        XCTAssertEqual(StatsCalendar.number(try key("1970-01-01")), 0)
        XCTAssertEqual(StatsCalendar.number(today), 20_803)
        XCTAssertEqual(StatsCalendar.number(try key("2024-02-29")), 19_782)
        XCTAssertEqual(StatsCalendar.weekday(try key("1970-01-01")), .thursday)
        XCTAssertEqual(StatsCalendar.weekday(today), .wednesday)
        XCTAssertEqual(StatsCalendar.weekday(try key("2026-12-14")), .monday)
        XCTAssertEqual(StatsCalendar.weekday(try key("2026-12-20")), .sunday)
        XCTAssertEqual(StatsCalendar.weekStart(20_803), 20_801)
        XCTAssertEqual(StatsCalendar.weekStart(20_801), 20_801)
        XCTAssertEqual(shifted(try key("2024-02-28"), by: 1), try key("2024-02-29"))
        XCTAssertEqual(shifted(try key("2026-12-31"), by: 1), try key("2027-01-01"))
        XCTAssertEqual(shifted(try key("2025-03-01"), by: -1), try key("2025-02-28"))
        XCTAssertNil(shifted(try key("0001-01-01"), by: -1))
        for number in stride(from: -719_000, through: 2_900_000, by: 997) {
            let day = try XCTUnwrap(StatsCalendar.key(number))
            XCTAssertEqual(StatsCalendar.number(day), number)
        }
    }

    func testMinutesCountFromTheDaysMidnight() throws {
        XCTAssertEqual(StatsCalendar.minutes(of: try time(today, 18, 10), on: today, timeZone: chicago), 1090)
        XCTAssertEqual(StatsCalendar.minutes(of: try time(today, 1, 30, nextMorning: true), on: today,
                                             timeZone: chicago), 1530)
    }

    // MARK: - Baseline

    func testBaselineWithNoHistoryIsNil() {
        XCTAssertNil(Stats.baseline(days: [], today: today))
    }

    func testBaselineWithThreeDays() throws {
        let days = try history(3) { [2: 4, 1: 6][$0] ?? 2 }
        let baseline = try XCTUnwrap(Stats.baseline(days: days, today: today))
        XCTAssertEqual(baseline.perDay, 4)
        XCTAssertEqual(baseline.countingDays, 3)
        XCTAssertEqual(baseline.perWeekday, [.sunday: 2, .monday: 4, .tuesday: 6])
        XCTAssertEqual(baseline.usual(on: .tuesday), 6)
        XCTAssertEqual(baseline.usual(on: .friday), 4)
    }

    func testBaselineOverFourWeeksLeavesDaysOffOut() throws {
        let days = try history(28, kind: weekdaysOnly) { [self] in weekdaysOnly($0) == .dayOff ? 20 : 5 }
        let baseline = try XCTUnwrap(Stats.baseline(days: days, today: today))
        XCTAssertEqual(baseline.perDay, 5)
        XCTAssertEqual(baseline.countingDays, 20)
        XCTAssertEqual(Set(baseline.perWeekday.keys), [.monday, .tuesday, .wednesday, .thursday, .friday])
        XCTAssertEqual(baseline.usual(on: .saturday), 5)
    }

    func testBaselineOverAYearUsesTheLast28Days() throws {
        var days = try history(365) { $0 <= 28 ? 4 : 10 }
        days.append(closed(today, 100))
        days.append(closed(try ago(-1), 100))
        let baseline = try XCTUnwrap(Stats.baseline(days: days, today: today))
        XCTAssertEqual(baseline.perDay, 4)
        XCTAssertEqual(baseline.countingDays, 28)
    }

    func testBaselineLeavesLapsedAndUnclosedDaysOut() throws {
        var days = try history(28, kind: { $0 <= 7 ? .lapsed : .counting }) { $0 <= 7 ? 0 : 3 }
        days[0] = DayRecord(day: try ago(28), commits: [try commit(1, "rmsy/shipped", weight: 50)])
        let baseline = try XCTUnwrap(Stats.baseline(days: days, today: today))
        XCTAssertEqual(baseline.perDay, 3)
        XCTAssertEqual(baseline.countingDays, 20)
    }

    // MARK: - Trend

    func testTrendNeedsTwoWeeksOfHistory() throws {
        XCTAssertEqual(Stats.trend(days: [], today: today), .notEnoughYet)
        XCTAssertEqual(Stats.trend(days: try history(3) { _ in 5 }, today: today), .notEnoughYet)
        XCTAssertEqual(Stats.trend(days: try history(7) { _ in 5 }, today: today), .notEnoughYet)
        XCTAssertEqual(Stats.trend(days: try history(13) { _ in 5 }, today: today), .notEnoughYet)
        XCTAssertEqual(try trend(Stats.trend(days: try history(14) { _ in 5 }, today: today)).direction, .steady)
    }

    func testTrendNeverComesFromOneWeekOfCountingDays() throws {
        let days = try history(14, kind: { $0 <= 7 ? .counting : .dayOff }) { _ in 5 }
        XCTAssertEqual(Stats.trend(days: days, today: today), .notEnoughYet)
    }

    func testTrendOverFourWeeks() throws {
        let steady = try trend(Stats.trend(days: try history(28) { _ in 5 }, today: today))
        XCTAssertEqual(steady, Stats.Trend(direction: .steady, recentPerDay: 5, baselinePerDay: 5))
        XCTAssertEqual(steady.difference, 0)
        XCTAssertEqual(steady.ratio, 0)

        let rising = try trend(Stats.trend(days: try history(28) { $0 <= 7 ? 8 : 4 }, today: today))
        XCTAssertEqual(rising, Stats.Trend(direction: .rising, recentPerDay: 8, baselinePerDay: 5))
        XCTAssertEqual(rising.difference, 3)
        XCTAssertEqual(rising.ratio, 0.6)

        let slowing = try trend(Stats.trend(days: try history(28) { $0 <= 7 ? 2 : 6 }, today: today))
        XCTAssertEqual(slowing.direction, .slowing)
        XCTAssertEqual(slowing.difference, -3)
        XCTAssertEqual(try XCTUnwrap(slowing.ratio), -0.6, accuracy: 1e-9)

        let small = try trend(Stats.trend(days: try history(28) { $0 <= 7 ? 11 : 10 }, today: today))
        XCTAssertEqual(small.direction, .steady)
        XCTAssertEqual(small.difference, 0.75)
    }

    func testTrendWithAZeroBaselineIsSteady() throws {
        let zero = try trend(Stats.trend(days: try history(28) { _ in 0 }, today: today))
        XCTAssertEqual(zero, Stats.Trend(direction: .steady, recentPerDay: 0, baselinePerDay: 0))
        XCTAssertNil(zero.ratio)
    }

    func testTrendIgnoresDaysOff() throws {
        let days = try history(28, kind: weekdaysOnly) { [self] back in
            weekdaysOnly(back) == .dayOff ? (back <= 7 ? 40 : 0) : 5
        }
        XCTAssertEqual(try trend(Stats.trend(days: days, today: today)).direction, .steady)
    }

    func testTrendAfterALapsedWeek() throws {
        let days = try history(28, kind: { $0 <= 7 ? .lapsed : .counting }) { $0 <= 7 ? 0 : 5 }
        XCTAssertEqual(Stats.trend(days: days, today: today), .noRecentCountingDays)
    }

    func testTrendOverAYear() throws {
        let days = try history(365) { $0 <= 28 ? 5 : 50 }
        XCTAssertEqual(try trend(Stats.trend(days: days, today: today)).direction, .steady)
    }

    // MARK: - Sustained run

    func testSustainedRunNeedsThreeRisingWeeks() throws {
        XCTAssertFalse(Stats.isSustainedRun(days: [], today: today))
        XCTAssertFalse(Stats.isSustainedRun(days: try history(3) { _ in 9 }, today: today))
        XCTAssertFalse(Stats.isSustainedRun(days: try history(365) { _ in 5 }, today: today))

        // Doubling every week for three weeks.
        let perWeek = [1: 16, 2: 8, 3: 4, 4: 2]
        let run = try history(56) { perWeek[($0 + 6) / 7] ?? 1 }
        XCTAssertTrue(Stats.isSustainedRun(days: run, today: today))

        let twoWeeks = try history(56) { [1: 16, 2: 8][($0 + 6) / 7] ?? 4 }
        XCTAssertFalse(Stats.isSustainedRun(days: twoWeeks, today: today))
    }

    // MARK: - Usual finish

    func testUsualFinishWithTooFewDaysIsNil() throws {
        XCTAssertNil(Stats.usualFinish(on: .wednesday, days: [], today: today, timeZone: chicago))
        let three = try (1...3).map { closed(try ago($0), 5, metAt: try time(try ago($0), 15, 0)) }
        XCTAssertNil(Stats.usualFinish(on: .monday, days: three, today: today, timeZone: chicago))
        XCTAssertNil(Stats.compareFinish(goalMetAt: try time(today, 12, 0), today: today, days: three,
                                         timeZone: chicago))
    }

    func testUsualFinishIsTheMedianOverEightWeeks() throws {
        // Wednesdays, 1 to 8 weeks back; the last is after midnight.
        let finishes = [(10, 0), (11, 0), (18, 10), (18, 20), (20, 0), (11, 40), (13, 20), (1, 30)]
        var days = try finishes.enumerated().map { index, finish -> DayRecord in
            let day = try ago((index + 1) * 7)
            return closed(day, 5, metAt: try time(day, finish.0, finish.1, nextMorning: index == 7))
        }
        // Nine weeks back is outside; a day off and a goal never met don't count.
        days.append(closed(try ago(63), 5, metAt: try time(try ago(63), 0, 1)))
        days[0] = closed(try ago(7), 9, kind: .dayOff, metAt: try time(try ago(7), 6, 0))
        days.append(closed(try ago(1), 2))

        let usual = try XCTUnwrap(Stats.usualFinish(on: .wednesday, days: days, today: today, timeZone: chicago))
        // 660, 700, 800, 1090, 1100, 1200, 1530: the middle one.
        XCTAssertEqual(usual, Stats.UsualFinish(weekday: .wednesday, minutes: 1090, samples: 7))

        let comparison = try XCTUnwrap(Stats.compareFinish(goalMetAt: try time(today, 14, 47), today: today,
                                                           days: days, timeZone: chicago))
        XCTAssertEqual(comparison, Stats.FinishComparison(usual: usual, minutes: 887))
        XCTAssertEqual(comparison.difference, -203)
    }

    func testUsualFinishAveragesTheTwoMiddleDays() throws {
        let days = try [(7, 10), (14, 12), (21, 14), (28, 16)].map { back, hour in
            closed(try ago(back), 5, metAt: try time(try ago(back), hour, 0))
        }
        let usual = try XCTUnwrap(Stats.usualFinish(on: .wednesday, days: days, today: today, timeZone: chicago))
        XCTAssertEqual(usual.minutes, 13 * 60)
    }

    func testUsualFinishOverAYear() throws {
        let days = try (1...365).map { back in
            closed(try ago(back), 5, metAt: try time(try ago(back), back <= 56 ? 9 : 22, 0))
        }
        let usual = try XCTUnwrap(Stats.usualFinish(on: .friday, days: days, today: today, timeZone: chicago))
        XCTAssertEqual(usual, Stats.UsualFinish(weekday: .friday, minutes: 9 * 60, samples: 8))
    }

    // MARK: - This week

    func testWeekSoFarWithNoHistory() {
        let week = Stats.weekSoFar(days: [], today: Stats.Today(day: today, counted: 3, goal: 5))
        XCTAssertEqual(week.total, 3)
        XCTAssertEqual(week.best, .firstWeek)
        XCTAssertEqual(week.days.map(\.count), [nil, nil, 3, nil, nil, nil, nil])
        XCTAssertEqual(week.days.first?.day.rawValue, "2026-12-14")
        XCTAssertEqual(week.days.last?.day.rawValue, "2026-12-20")
    }

    func testWeekSoFarWithThreeDays() throws {
        let days = try history(3) { [3: 9, 2: 5, 1: 4][$0] ?? 0 }
        let week = Stats.weekSoFar(days: days, today: Stats.Today(day: today, counted: 3, goal: 5))
        XCTAssertEqual(week.days.map(\.count), [5, 4, 3, nil, nil, nil, nil])
        XCTAssertEqual(week.total, 12)
        XCTAssertEqual(week.best, .bestOnRecord)
    }

    func testBestWeekSince() throws {
        // Mondays: last week 12-07, then 11-30, 11-23. This week so far: 12.
        func weeks(_ totals: [Int]) throws -> [DayRecord] {
            try totals.enumerated().map { index, total in closed(try ago(9 + index * 7), total) }
        }
        let now = Stats.Today(day: today, counted: 12, goal: 5)
        XCTAssertEqual(Stats.weekSoFar(days: try weeks([10, 8, 20]), today: now).best,
                       .bestSince(try key("2026-11-23")))
        XCTAssertEqual(Stats.weekSoFar(days: try weeks([10, 8, 11]), today: now).best, .bestOnRecord)
        XCTAssertEqual(Stats.weekSoFar(days: try weeks([12]), today: now).best, .notBest)
        XCTAssertEqual(Stats.weekSoFar(days: try weeks([15, 1]), today: now).best, .notBest)
        XCTAssertEqual(Stats.weekSoFar(days: try weeks([1]), today: Stats.Today(day: today, counted: 0, goal: 5)).best,
                       .notBest)
    }

    func testWeekSoFarCountsDaysOffAndLapsedWeeks() throws {
        // This week: Monday lapsed, Tuesday a day off. Last week: lapsed,
        // nothing shipped. The week before: two days off, 20 commits.
        let days = [closed(try ago(2), 4, kind: .lapsed), closed(try ago(1), 6, kind: .dayOff),
                    closed(try ago(10), 10, kind: .dayOff), closed(try ago(11), 10, kind: .dayOff)]
            + (try (3...9).map { closed(try ago($0), 0, kind: .lapsed) })
        let week = Stats.weekSoFar(days: days, today: Stats.Today(day: today, counted: 9, goal: 5))
        XCTAssertEqual(week.days.map(\.kind), [.lapsed, .dayOff, nil, nil, nil, nil, nil])
        XCTAssertEqual(week.total, 19)
        XCTAssertEqual(week.best, .bestSince(try key("2026-11-30")))
    }

    func testWeekSoFarOverAYear() throws {
        let days = try history(365) { $0 == 100 ? 50 : 2 }
        let week = Stats.weekSoFar(days: days, today: Stats.Today(day: today, counted: 20, goal: 5))
        XCTAssertEqual(week.total, 24)
        // 100 days ago was in the week of Monday, September 7.
        XCTAssertEqual(week.best, .bestSince(try key("2026-09-07")))
    }

    // MARK: - This year

    func testYearSoFarWithNoHistoryIsToday() {
        let year = Stats.yearSoFar(days: [], today: Stats.Today(day: today, counted: 3, goal: 5))
        XCTAssertEqual(year, Stats.YearSoFar(year: 2026, total: 3, days: 1))
        XCTAssertEqual(year.perDay, 3)
        let nothing = Stats.yearSoFar(days: [], today: Stats.Today(day: today, counted: 0, goal: 5))
        XCTAssertEqual(nothing.perDay, 0)
    }

    func testYearSoFarWithThreeDays() throws {
        let days = try history(3) { _ in 3 }
        let year = Stats.yearSoFar(days: days, today: Stats.Today(day: today, counted: 1, goal: 5))
        XCTAssertEqual(year, Stats.YearSoFar(year: 2026, total: 10, days: 4))
        XCTAssertEqual(year.perDay, 2.5)
    }

    func testYearSoFarOverAYearStartsOnJanuaryFirst() throws {
        // 365 days back reaches into December 2025, which doesn't count.
        let days = try history(365, kind: weekdaysOnly) { _ in 4 }
        let year = Stats.yearSoFar(days: days, today: Stats.Today(day: today, counted: 3, goal: 5))
        XCTAssertEqual(year.year, 2026)
        XCTAssertEqual(year.days, 350)
        XCTAssertEqual(year.total, 349 * 4 + 3)
        XCTAssertEqual(year.perDay, Double(349 * 4 + 3) / 350, accuracy: 1e-9)
    }

    func testYearSoFarStartsAtTheFirstRecord() throws {
        let days = [closed(try key("2026-10-01"), 10), DayRecord(day: try key("2026-12-01"))]
        let year = Stats.yearSoFar(days: days, today: Stats.Today(day: today, counted: 0, goal: 5))
        XCTAssertEqual(year.days, 77)
        XCTAssertEqual(year.total, 10)
    }

    func testYearSoFarStartsOnJanuaryFirstAfterAGapInTheRecords() throws {
        let days = [closed(try key("2025-12-20"), 6), closed(try key("2026-01-11"), 4)]
        let year = Stats.yearSoFar(days: days, today: Stats.Today(day: today, counted: 0, goal: 5))
        XCTAssertEqual(year.days, 350)
        XCTAssertEqual(year.total, 4)
    }

    // MARK: - Grid

    func testGridLevelsFollowEachDaysGoal() throws {
        let days = [closed(try ago(5), 0), closed(try ago(4), 2), closed(try ago(3), 3),
                    closed(try ago(2), 5, goal: 10), closed(try ago(1), 8),
                    DayRecord(day: try ago(6), commits: [try commit(1, "rmsy/shipped")])]
        let grid = Stats.grid(days: days, from: try ago(6), through: try ago(-1),
                              today: Stats.Today(day: today, counted: 5, goal: 5))
        XCTAssertEqual(grid.map(\.count), [nil, 0, 2, 3, 5, 8, 5, nil])
        XCTAssertEqual(grid.map(\.level), [.empty, .empty, .low, .partial, .partial, .high, .met, .empty])
        XCTAssertEqual(grid.map(\.goal), [nil, 5, 5, 5, 10, 5, 5, nil])
        XCTAssertEqual(grid.last?.day.rawValue, "2026-12-17")
    }

    func testGridWithNoHistoryAndOverAYear() throws {
        let now = Stats.Today(day: today, counted: 0, goal: 5)
        let empty = Stats.grid(days: [], from: try ago(83), through: today, today: now)
        XCTAssertEqual(empty.count, 84)
        XCTAssertTrue(empty.dropLast().allSatisfy { $0.count == nil && $0.level == .empty })
        XCTAssertEqual(empty.last?.count, 0)

        let year = Stats.grid(days: try history(365) { $0 % 9 }, from: try ago(364), through: today, today: now)
        XCTAssertEqual(year.count, 365)
        XCTAssertEqual(year.first?.count, 364 % 9)
        XCTAssertEqual(Set(year.map(\.level)), Set(HistoryLevel.allCases))

        XCTAssertEqual(Stats.grid(days: [], from: today, through: try ago(1), today: now), [])
    }

    // MARK: - Repos

    func testRepoBreakdownWithNoHistory() throws {
        let breakdown = Stats.repoBreakdown(days: [], from: try ago(7), through: try ago(1)) { _ in true }
        XCTAssertEqual(breakdown, Stats.RepoBreakdown(repos: [], total: 0, previousTotal: 0))
        XCTAssertEqual(Stats.repoBreakdown(days: [], from: today, through: try ago(1)) { _ in true }.repos, [])
    }

    func testRepoBreakdownShiftsAgainstThePeriodBefore() throws {
        let days = [
            // The period before: 14 to 8 days ago.
            closed(try ago(14), 3, commits: [try commit(1, "rmsy/site", weight: 3)]),
            closed(try ago(8), 2, commits: [try commit(2, "rmsy/Shipped"), try commit(3, "rmsy/dotfiles")]),
            // The period: 7 to 1 days ago, and today, which is outside it.
            closed(try ago(7), 4, commits: [try commit(4, "rmsy/shipped", weight: 4)]),
            closed(try ago(1), 2, commits: [try commit(5, "RMSY/shipped"), try commit(6, "rmsy/worker")]),
            DayRecord(day: today, commits: [try commit(7, "rmsy/site", weight: 9)]),
        ]
        let breakdown = Stats.repoBreakdown(days: days, from: try ago(7), through: try ago(1)) { _ in true }
        XCTAssertEqual(breakdown.total, 6)
        XCTAssertEqual(breakdown.previousTotal, 5)
        XCTAssertEqual(breakdown.repos, [
            Stats.RepoCount(repo: "RMSY/shipped", commits: 5, previousCommits: 1, share: 5.0 / 6),
            Stats.RepoCount(repo: "rmsy/worker", commits: 1, previousCommits: 0, share: 1.0 / 6),
            Stats.RepoCount(repo: "rmsy/site", commits: 0, previousCommits: 3, share: 0),
            Stats.RepoCount(repo: "rmsy/dotfiles", commits: 0, previousCommits: 1, share: 0),
        ])
        XCTAssertEqual(breakdown.repos.map(\.change), [4, 1, -3, -1])

        let filtered = Stats.repoBreakdown(days: days, from: try ago(7), through: try ago(1)) {
            $0.repo.lowercased() != "rmsy/worker"
        }
        XCTAssertEqual(filtered.total, 5)
        XCTAssertEqual(filtered.repos.first?.share, 1)
    }

    func testRepoBreakdownOverAYear() throws {
        let days = try (1...365).map { back in
            closed(try ago(back), 1, commits: [try commit(back, back <= 182 ? "rmsy/shipped" : "rmsy/site")])
        }
        let breakdown = Stats.repoBreakdown(days: days, from: try ago(28), through: try ago(1)) { _ in true }
        XCTAssertEqual(breakdown.repos.map(\.repo), ["rmsy/shipped"])
        XCTAssertEqual(breakdown.repos.first?.share, 1)
        XCTAssertEqual(breakdown.previousTotal, 28)
    }
}
