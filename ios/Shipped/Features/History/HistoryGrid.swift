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
    /// lapsed day never takes a goal-met shade, which says the goal was met.
    var level: HistoryLevel? {
        switch kind {
        case .upcoming, .beforeInstall:
            return nil
        case .unrecorded:
            return .empty
        case .counting:
            guard let count, let goal else { return .empty }
            return HistoryLevel(commits: count, goal: goal)
        case .dayOff, .lapsed:
            guard let count, count > 0 else { return .empty }
            // Shade by commits against the goal in effect, below "met".
            return min(HistoryLevel(commits: count, goal: max(goal ?? count, 1)), .partial)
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
        HistoryCalendar.days(from: firstDay, to: today) < Self.newUserDays
    }

    init(records: [DayRecord], today: DayKey, firstWeekday: Weekday) {
        self.today = today
        let first = records.map(\.day).min().map { min($0, today) } ?? today
        firstDay = first
        let firstWeek = HistoryCalendar.weekStart(of: first, firstWeekday: firstWeekday)
        let lastWeek = HistoryCalendar.weekStart(of: today, firstWeekday: firstWeekday)
        let count = HistoryCalendar.days(from: firstWeek, to: lastWeek) / 7 + 1
        weekStarts = (0..<count).compactMap { HistoryCalendar.adding(days: $0 * 7, to: firstWeek) }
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
              let last = HistoryCalendar.adding(days: 6, to: lastStart) else { return [] }
        let stats = Stats.Today(day: today, counted: todayCount ?? 0, goal: goal)
        let grid = Stats.grid(days: records, from: first, through: last, today: stats)
        let byDay = Dictionary(grid.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        return weekStarts.map { start in
            let days = (0..<7).compactMap { offset -> HistoryDay? in
                guard let key = HistoryCalendar.adding(days: offset, to: start) else { return nil }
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

/// Whole-day arithmetic on day keys, with no time zone: each key is noon
/// UTC on its date.
enum HistoryCalendar {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    static func date(of key: DayKey) -> Date? {
        calendar.date(from: DateComponents(year: key.year, month: key.month, day: key.day, hour: 12))
    }

    static func key(of date: Date) -> DayKey? {
        key(of: date, calendar: calendar)
    }

    static func adding(days: Int, to key: DayKey) -> DayKey? {
        guard let date = date(of: key), let moved = calendar.date(byAdding: .day, value: days, to: date) else {
            return nil
        }
        return self.key(of: moved)
    }

    /// Whole days from `start` to `end`; negative when `end` is earlier.
    static func days(from start: DayKey, to end: DayKey) -> Int {
        guard let from = date(of: start), let to = date(of: end) else { return 0 }
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    static func weekday(of key: DayKey) -> Weekday {
        guard let date = date(of: key) else { return .monday }
        return weekday(calendarWeekday: calendar.component(.weekday, from: date))
    }

    /// The weekday Foundation numbers `value`: 1 is Sunday, 7 Saturday.
    static func weekday(calendarWeekday value: Int) -> Weekday {
        let order: [Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return order[((value - 1) % 7 + 7) % 7]
    }

    /// The day that starts the week holding `key`, for weeks that start on
    /// `firstWeekday`.
    static func weekStart(of key: DayKey, firstWeekday: Weekday) -> DayKey {
        let order = Weekday.allCases
        let index = order.firstIndex(of: weekday(of: key)) ?? 0
        let firstIndex = order.firstIndex(of: firstWeekday) ?? 0
        let back = (index - firstIndex + 7) % 7
        return adding(days: -back, to: key) ?? key
    }

    /// The calendar day `date` falls on in `timeZone`.
    static func key(of date: Date, in timeZone: TimeZone) -> DayKey? {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        return key(of: date, calendar: local)
    }

    private static func key(of date: Date, calendar: Calendar) -> DayKey? {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return DayKey(year: year, month: month, day: day)
    }

    /// The day as a date in `timeZone`, at noon, for formatting.
    static func date(of key: DayKey, in timeZone: TimeZone) -> Date? {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        return local.date(from: DateComponents(year: key.year, month: key.month, day: key.day, hour: 12))
    }
}
