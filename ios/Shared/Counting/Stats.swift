// Stats.swift
import Foundation

/// The numbers Recap, After the goal, History and You show, computed from
/// daily records so those screens do no arithmetic of their own: the 28-day
/// baseline, the trend against it, a sustained run, the usual finish time,
/// this week and this year so far, the repo breakdown and the grid.
///
/// Pure: no clock, store or network. The caller passes the day it is and
/// today's progress, and every function ignores records after today.
///
/// A past day's count is the one its close wrote (`DayClose.counted`, by the
/// settings in effect that day). A past day with no close has no count: it
/// is left out of averages and adds nothing to totals.
public enum Stats {
    /// How many days before today the baseline covers.
    public static let baselineDays = 28
    /// How many days before today make up "this week" for the trend.
    public static let recentDays = 7
    /// The fewest closed days, of the 28 before today, a trend needs.
    public static let minimumTrendHistory = 14
    /// A change smaller than this share of the baseline, either way, is steady.
    public static let steadyBand = 0.15
    /// How many weekly checks in a row the trend must be rising for a
    /// sustained run: today's, a week ago's and two weeks ago's.
    public static let sustainedRunWeeks = 3
    /// How many weeks back the usual finish time looks.
    public static let finishWeeks = 8
    /// The fewest days met on a weekday that give a usual finish time.
    public static let minimumFinishSamples = 3

    /// Today: the day it is and its progress so far.
    public struct Today: Equatable, Sendable {
        public var day: DayKey
        /// Today's progress, from `DayProgress.counted`.
        public var counted: Int
        /// The goal in effect now.
        public var goal: Int

        public init(day: DayKey, counted: Int, goal: Int) {
            self.day = day
            self.counted = counted
            self.goal = goal
        }
    }

    // MARK: - Baseline

    /// Commits per counting day over the 28 days before today.
    public struct Baseline: Equatable, Sendable {
        /// The average over every counting day.
        public var perDay: Double
        /// The average over each weekday's counting days. A weekday with no
        /// counting day in the 28 is missing.
        public var perWeekday: [Weekday: Double]
        /// How many counting days the average is over.
        public var countingDays: Int

        public init(perDay: Double, perWeekday: [Weekday: Double], countingDays: Int) {
            self.perDay = perDay
            self.perWeekday = perWeekday
            self.countingDays = countingDays
        }

        /// The usual day for a weekday: its own average, or the overall one
        /// when that weekday has none.
        public func usual(on weekday: Weekday) -> Double {
            perWeekday[weekday] ?? perDay
        }
    }

    /// The baseline over the 28 days before `today`: closed counting days
    /// only, so days off and lapsed days neither raise nor lower it. Today is
    /// left out because it isn't over. `nil` when none of the 28 is a closed
    /// counting day.
    public static func baseline(days: [DayRecord], today: DayKey) -> Baseline? {
        baseline(StatsHistory(days), before: StatsCalendar.number(today), length: baselineDays)
    }

    static func baseline(_ history: StatsHistory, before today: Int, length: Int) -> Baseline? {
        var total = 0
        var count = 0
        var weekdayTotals: [Weekday: (total: Int, count: Int)] = [:]
        for number in (today - length)..<today {
            guard let counted = history.countingDayCount(number) else { continue }
            total += counted
            count += 1
            let weekday = StatsCalendar.weekday(number)
            let sofar = weekdayTotals[weekday] ?? (0, 0)
            weekdayTotals[weekday] = (sofar.total + counted, sofar.count + 1)
        }
        guard count > 0 else { return nil }
        return Baseline(perDay: Double(total) / Double(count),
                        perWeekday: weekdayTotals.mapValues { Double($0.total) / Double($0.count) },
                        countingDays: count)
    }

    // MARK: - Trend

    public enum Direction: String, Equatable, Sendable {
        case rising, steady, slowing
    }

    /// The 7 days before today against the 28-day baseline.
    public struct Trend: Equatable, Sendable {
        public var direction: Direction
        /// Commits per counting day over the 7 days before today.
        public var recentPerDay: Double
        public var baselinePerDay: Double

        public init(direction: Direction, recentPerDay: Double, baselinePerDay: Double) {
            self.direction = direction
            self.recentPerDay = recentPerDay
            self.baselinePerDay = baselinePerDay
        }

        /// The size of the change, in commits per day.
        public var difference: Double { recentPerDay - baselinePerDay }

        /// The difference as a share of the baseline (0.25 is 25% more).
        /// `nil` when the baseline is 0.
        public var ratio: Double? { baselinePerDay > 0 ? difference / baselinePerDay : nil }
    }

    public enum TrendResult: Equatable, Sendable {
        /// Fewer than 14 closed days in the 28 before today, or no counting
        /// day before the last 7: never a trend from one week.
        case notEnoughYet
        /// No counting day in the last 7 (all days off, lapsed, or not
        /// closed), so there is nothing to compare.
        case noRecentCountingDays
        case trend(Trend)
    }

    /// This week (the 7 days before today) against the 28-day baseline.
    /// Today is left out because it isn't over.
    public static func trend(days: [DayRecord], today: DayKey) -> TrendResult {
        trend(StatsHistory(days), before: StatsCalendar.number(today))
    }

    static func trend(_ history: StatsHistory, before today: Int) -> TrendResult {
        let window = (today - baselineDays)..<today
        let recentStart = today - recentDays
        guard window.filter({ history.close($0) != nil }).count >= minimumTrendHistory,
              window.contains(where: { $0 < recentStart && history.countingDayCount($0) != nil }),
              let baseline = Self.baseline(history, before: today, length: baselineDays) else {
            return .notEnoughYet
        }
        guard let recent = Self.baseline(history, before: today, length: recentDays) else {
            return .noRecentCountingDays
        }
        var trend = Trend(direction: .steady, recentPerDay: recent.perDay, baselinePerDay: baseline.perDay)
        // The 7 days are inside the 28, so a baseline of 0 means a week of 0.
        switch trend.ratio ?? 0 {
        case steadyBand...: trend.direction = .rising
        case ...(-steadyBand): trend.direction = .slowing
        default: break
        }
        return .trend(trend)
    }

    // MARK: - Sustained run

    /// Whether the trend has been rising at each of the last
    /// `sustainedRunWeeks` weekly checks (today, 7 days ago, 14 days ago),
    /// for the recharge note. `false` whenever any of those checks has too
    /// little data.
    public static func isSustainedRun(days: [DayRecord], today: DayKey) -> Bool {
        let history = StatsHistory(days)
        let number = StatsCalendar.number(today)
        return (0..<sustainedRunWeeks).allSatisfy { week in
            guard case .trend(let found) = Self.trend(history, before: number - week * 7) else { return false }
            return found.direction == .rising
        }
    }
}

/// Day records by day, read the way `Stats` counts them. Expects one record
/// per day, as the store keeps them; if a day appears twice, the later wins.
struct StatsHistory {
    private let byNumber: [Int: DayRecord]

    init(_ days: [DayRecord]) {
        byNumber = Dictionary(days.map { (StatsCalendar.number($0.day), $0) }, uniquingKeysWith: { $1 })
    }

    var numbers: Dictionary<Int, DayRecord>.Keys { byNumber.keys }

    func record(_ number: Int) -> DayRecord? { byNumber[number] }

    /// How the day ended, if it has.
    func close(_ number: Int) -> DayClose? { byNumber[number]?.close }

    /// The day's count, if it closed as a counting day.
    func countingDayCount(_ number: Int) -> Int? {
        guard let close = close(number), close.kind == .counting else { return nil }
        return close.counted
    }
}
