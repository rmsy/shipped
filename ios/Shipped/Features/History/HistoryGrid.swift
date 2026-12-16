// HistoryGrid.swift
// What History draws, worked out from the day records: whole weeks,
// starting on the locale's first weekday, from the week Shipped was set up
// through this week, each day with its count, its goal and how it went.
// Pure, so the tests can check it without a screen.
import Foundation
import SharedKit

/// One day on History.
struct HistoryDay: Identifiable, Equatable {
    enum Kind: Equatable {
        /// After today: drawn empty and can't be selected.
        case upcoming
        /// Before the first day Shipped kept a record of.
        case beforeInstall
        /// A day that needed its goal (today too, while it counts).
        case counting
        /// A day the user doesn't count.
        case dayOff
        /// The subscription had lapsed.
        case lapsed
        /// A past day with no record of how it ended.
        case unrecorded
    }

    let day: DayKey
    let kind: Kind
    let isToday: Bool
    /// Its count; `nil` when there is none to show (upcoming, before
    /// install, no record, or today before its count is known).
    let count: Int?
    /// The goal in effect that day, whatever kind of day it was; shades
    /// a day off's commits.
    let goal: Int?

    var id: DayKey { day }

    /// The goal the day was held to: a counting day's only.
    var countingGoal: Int? { kind == .counting ? goal : nil }

    var isSelectable: Bool { kind != .upcoming }

    /// Whether the goal was met on a day that counted.
    var isGoalMet: Bool {
        guard kind == .counting, let count, let goal else { return false }
        return count >= goal
    }

    /// The cell's shade, or `nil` for a cell drawn empty. A day off or a
    /// lapsed day keeps its true shade; `isGoalMet`, not the shade, decides
    /// the goal-met mark.
    var level: HistoryLevel? {
        switch kind {
        case .upcoming, .beforeInstall:
            return nil
        case .unrecorded:
            return .empty
        case .counting, .dayOff, .lapsed:
            // Commits against the goal in effect, whatever kind of day.
            guard let count, let goal else { return .empty }
            return HistoryLevel(commits: count, goal: goal)
        }
    }

    /// How many commits short of the goal, for a counting day that missed it.
    var shortBy: Int? {
        guard kind == .counting, let count, let goal, count < goal else { return nil }
        return goal - count
    }
}

/// One week on History, oldest day first.
struct HistoryWeek: Identifiable, Equatable {
    let start: DayKey
    let days: [HistoryDay]

    var id: DayKey { start }

    /// Counting days in the week that have ended (or today, once met).
    var countingDays: [HistoryDay] {
        days.filter { $0.kind == .counting && ($0.isGoalMet || !$0.isToday) }
    }

    var metDays: Int { countingDays.filter(\.isGoalMet).count }
}

/// Everything the screen needs to lay History out.
struct HistoryGrid: Equatable {
    /// Every week from the one Shipped was set up in through this week,
    /// oldest first. The screen shows the last ones and loads older ones as
    /// they scroll into view.
    let weekStarts: [DayKey]
    let today: DayKey
    /// The first day with a record.
    let firstDay: DayKey

    /// How many weeks History shows before scrolling back.
    static let pageWeeks = 12
    /// Days since set up under which History shows its welcome.
    static let newUserDays = 7

    /// True while the user has had Shipped for under a week.
    var isNew: Bool {
        firstDay.days(to: today) < Self.newUserDays
    }

    init(records: [DayRecord], today: DayKey, firstWeekday: Weekday) {
        self.today = today
        let first = records.map(\.day).min().map { min($0, today) } ?? today
        firstDay = first
        let firstWeek = first.weekStart(firstWeekday: firstWeekday) ?? first
        let lastWeek = today.weekStart(firstWeekday: firstWeekday) ?? today
        weekStarts = stride(from: firstWeek.dayNumber, through: lastWeek.dayNumber, by: 7)
            .compactMap(DayKey.init(dayNumber:))
    }
}

/// Builds the days of History's weeks.
struct HistoryDays {
    let records: [DayRecord]
    let today: DayKey
    /// Today's count by the current settings; `nil` until it is known.
    let todayCount: Int?
    /// The goal in effect now.
    let goal: Int
    /// What kind of day today is: `.counting`, `.dayOff` or `.lapsed`.
    let todayKind: HistoryDay.Kind
    let firstDay: DayKey

    /// What kind of day today is. A day off stays a day off when the
    /// subscription has lapsed too, as a closed day does.
    static func todayKind(isCountingDay: Bool, subscription: SubscriptionState?) -> HistoryDay.Kind {
        guard isCountingDay else { return .dayOff }
        guard let status = subscription?.status else { return .counting }
        switch status {
        case .expired, .billingRetry: return .lapsed
        case .none, .trial, .active, .gracePeriod: return .counting
        }
    }

    /// The days of the weeks that start on `weekStarts`, a week each.
    func weeks(starting weekStarts: [DayKey]) -> [HistoryWeek] {
        guard let first = weekStarts.first, let lastStart = weekStarts.last,
              let last = lastStart.adding(days: 6) else { return [] }
        let stats = Stats.Today(day: today, counted: todayCount ?? 0, goal: goal)
        let grid = Stats.grid(days: records, from: first, through: last, today: stats)
        let byDay = Dictionary(grid.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        return weekStarts.map { start in
            let days = (0..<7).compactMap { offset -> HistoryDay? in
                guard let key = start.adding(days: offset) else { return nil }
                return day(key, byDay[key])
            }
            return HistoryWeek(start: start, days: days)
        }
    }

    private func day(_ key: DayKey, _ grid: Stats.GridDay?) -> HistoryDay {
        if key > today {
            return HistoryDay(day: key, kind: .upcoming, isToday: false, count: nil, goal: nil)
        }
        if key == today {
            return HistoryDay(day: key, kind: todayKind, isToday: true, count: todayCount, goal: goal)
        }
        if key < firstDay {
            return HistoryDay(day: key, kind: .beforeInstall, isToday: false, count: nil, goal: nil)
        }
        guard let grid, let count = grid.count, let kind = grid.kind else {
            return HistoryDay(day: key, kind: .unrecorded, isToday: false, count: nil, goal: nil)
        }
        let mapped: HistoryDay.Kind = switch kind {
        case .counting: .counting
        case .dayOff: .dayOff
        case .lapsed: .lapsed
        }
        return HistoryDay(day: key, kind: mapped, isToday: false, count: count, goal: grid.goal)
    }
}

/// A day key's conversions to and from a `Date` in a time zone. Whole-day
/// arithmetic is `DayKey`'s own (`DayMath.swift`).
enum HistoryCalendar {
    /// The calendar day `date` falls on in `timeZone`.
    static func key(of date: Date, in timeZone: TimeZone) -> DayKey? {
        let parts = calendar(in: timeZone).dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return DayKey(year: year, month: month, day: day)
    }

    /// The day as a date in `timeZone`, at noon, for formatting.
    static func date(of key: DayKey, in timeZone: TimeZone) -> Date? {
        calendar(in: timeZone).date(from: DateComponents(year: key.year, month: key.month, day: key.day, hour: 12))
    }

    private static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
