import Foundation

/// What the This week widget shows: each day of the week holding today, with
/// its commits and how it went. Weeks start on the locale's first weekday,
/// as on History.
///
/// Pure, like `WidgetModel`: the values, the time, the zone and the first
/// weekday are passed in. A day that has ended answers from its `close`; one
/// not closed yet (today, or a day the day end hasn't reached) is worked out
/// by the settings in effect now, as it will close.
public struct WidgetWeek: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        public enum Kind: Equatable, Sendable {
            /// After today.
            case upcoming
            /// Before the first day Shipped kept a record of.
            case beforeStart
            /// A day that needed its goal, today included while it counts.
            case counting(counted: Int, goal: Int)
            /// A day the user doesn't count.
            case dayOff(counted: Int)
            /// The subscription had lapsed.
            case lapsed(counted: Int)
        }

        public var day: DayKey
        public var kind: Kind
        public var isToday: Bool

        public init(day: DayKey, kind: Kind, isToday: Bool = false) {
            self.day = day
            self.kind = kind
            self.isToday = isToday
        }

        public var id: DayKey { day }

        /// The day's commits; `nil` for a day after today or before Shipped
        /// started.
        public var counted: Int? {
            switch kind {
            case .upcoming, .beforeStart: return nil
            case .counting(let counted, _), .dayOff(let counted), .lapsed(let counted): return counted
            }
        }

        /// Whether the goal was met on a day that counted.
        public var isGoalMet: Bool {
            guard case .counting(let counted, let goal) = kind else { return false }
            return counted >= goal
        }
    }

    /// Seven days, from the first day of the week.
    public var days: [Day]

    public init(days: [Day]) {
        self.days = days
    }

    /// The counting days so far: those that have ended, and today once its
    /// goal is met. Today still in progress isn't one yet.
    public var countingDaysSoFar: Int {
        days.filter { day in
            guard case .counting = day.kind else { return false }
            return !day.isToday || day.isGoalMet
        }.count
    }

    /// The counting days whose goal was met, today included.
    public var metDays: Int {
        days.filter(\.isGoalMet).count
    }

    /// How tall each day's bar is, from 0 to 1: its commits against the most
    /// any day this week had, or the most any counting day asked for, so a
    /// day that met its goal never looks short beside one that didn't.
    public func barFraction(_ day: Day) -> Double {
        guard let counted = day.counted else { return 0 }
        let tallest = days.map { day -> Int in
            if case .counting(let counted, let goal) = day.kind { return max(counted, goal) }
            return day.counted ?? 0
        }.max() ?? 0
        return tallest > 0 ? min(Double(counted) / Double(tallest), 1) : 0
    }
}

extension WidgetWeek {
    /// The week holding `now`'s day, for weeks that start on `firstWeekday`.
    public static func make(_ input: WidgetInput, at now: Date, timeZone: TimeZone,
                            firstWeekday: Weekday) throws -> WidgetWeek {
        let settings = input.settings
        let today = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day
        let records = Dictionary(input.days.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        let firstRecord = input.days.map(\.day).min()
        let back = weekdayIndex(today.weekday) - weekdayIndex(firstWeekday)
        let start = today.adding(days: -((back % 7 + 7) % 7)) ?? today

        let days = try (0..<7).compactMap { offset -> Day? in
            guard let day = start.adding(days: offset) else { return nil }
            if day > today { return Day(day: day, kind: .upcoming) }
            guard let record = records[day] else {
                // No record: before Shipped started, or a day it never wrote
                // to, which closes with nothing counted.
                if day < (firstRecord ?? today) { return Day(day: day, kind: .beforeStart) }
                return Day(day: day, kind: openKind(counted: 0, day: day, settings: settings), isToday: day == today)
            }
            if let close = record.close {
                let kind: Day.Kind
                switch close.kind {
                case .counting: kind = .counting(counted: close.counted, goal: close.goal)
                case .dayOff: kind = .dayOff(counted: close.counted)
                case .lapsed: kind = .lapsed(counted: close.counted)
                }
                return Day(day: day, kind: kind, isToday: day == today)
            }
            let counted = try DayProgress.counted(record, settings: settings, timeZone: timeZone)
            return Day(day: day, kind: openKind(counted: counted, day: day, settings: settings), isToday: day == today)
        }
        return WidgetWeek(days: days)
    }

    /// A day not closed yet, by the settings in effect now.
    private static func openKind(counted: Int, day: DayKey, settings: UserSettings) -> Day.Kind {
        DayProgress.isCountingDay(day, settings: settings)
            ? .counting(counted: counted, goal: settings.goal.value)
            : .dayOff(counted: counted)
    }

    /// Where `weekday` falls in a week that starts on Monday, 0 to 6.
    private static func weekdayIndex(_ weekday: Weekday) -> Int {
        Weekday.allCases.firstIndex(of: weekday) ?? 0
    }
}
