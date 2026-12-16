import Foundation

/// What the This week widget shows: each day of the week holding today, with
/// its commits and how it went. Weeks start on the locale's first weekday,
/// as on History.
///
/// Pure, like `WidgetModel`: the values and the first weekday are passed in,
/// and today comes from the entry's `WidgetModel`, so today's bar always
/// agrees with today's number. Past days come from `Stats.grid`, as History
/// draws them.
public struct WidgetWeek: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        public enum Kind: Equatable, Sendable {
            /// After today.
            case upcoming
            /// A past day with no record of how it ended, before Shipped
            /// started or since.
            case unrecorded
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

        /// The day's commits; `nil` for a day after today or with no record.
        public var counted: Int? {
            switch kind {
            case .upcoming, .unrecorded: return nil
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
    public let days: [Day]
    /// The most commits any day had, or any counting day asked for: the
    /// height of a full bar.
    private let tallest: Int

    public init(days: [Day]) {
        self.days = days
        tallest = days.map { day -> Int in
            if case .counting(let counted, let goal) = day.kind { return max(counted, goal) }
            return day.counted ?? 0
        }.max() ?? 0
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

    /// How tall the day's bar is, from 0 to 1, against the week's tallest,
    /// so a day that met its goal never looks short beside one that didn't.
    public func barFraction(_ day: Day) -> Double {
        guard let counted = day.counted, tallest > 0 else { return 0 }
        return min(Double(counted) / Double(tallest), 1)
    }
}

extension WidgetWeek {
    /// The week holding `today`'s day, for weeks that start on
    /// `firstWeekday`. A past day not closed yet is closed as the day end
    /// will close it, as `WidgetModel.timeline` closes today for its next
    /// entry, so a bar doesn't vanish when the day turns over before
    /// anything has run.
    public static func make(_ input: WidgetInput, today: WidgetModel, timeZone: TimeZone,
                            firstWeekday: Weekday) throws -> WidgetWeek {
        let back = (weekdayIndex(today.day.weekday) - weekdayIndex(firstWeekday) + 7) % 7
        guard let start = today.day.adding(days: -back), let end = start.adding(days: 6) else {
            return WidgetWeek(days: [])
        }
        let lapsed = input.lastLock?.reason == .subscriptionEnded
        let records = try input.days.map { record -> DayRecord in
            guard record.close == nil, record.day < today.day, record.day >= start else { return record }
            let ends = try DayBoundary.interval(of: record.day, dayEnd: input.settings.dayEnd.value,
                                                timeZone: timeZone).end
            return try DayProgress.closeDay(record, settings: input.settings, timeZone: timeZone,
                                            closedAt: ends, subscriptionLapsed: lapsed)
        }
        let todayKind: Day.Kind
        switch today.state {
        case .counting(let counted, let goal): todayKind = .counting(counted: counted, goal: goal)
        case .dayOff(let counted): todayKind = .dayOff(counted: counted)
        case .notSetUp, .subscriptionEnded: todayKind = .counting(counted: 0, goal: input.settings.goal.value)
        }
        let stats = Stats.Today(day: today.day, counted: 0, goal: 0)
        let days = Stats.grid(days: records, from: start, through: end, today: stats).map { grid -> Day in
            if grid.day == today.day { return Day(day: grid.day, kind: todayKind, isToday: true) }
            if grid.day > today.day { return Day(day: grid.day, kind: .upcoming) }
            guard let counted = grid.count, let kind = grid.kind else { return Day(day: grid.day, kind: .unrecorded) }
            switch kind {
            case .counting: return Day(day: grid.day, kind: .counting(counted: counted, goal: grid.goal ?? counted))
            case .dayOff: return Day(day: grid.day, kind: .dayOff(counted: counted))
            case .lapsed: return Day(day: grid.day, kind: .lapsed(counted: counted))
            }
        }
        return WidgetWeek(days: days)
    }

    /// The weekday `Calendar` numbers `value`, where 1 is Sunday and 7 is
    /// Saturday: a locale's first weekday.
    public static func weekday(calendarWeekday value: Int) -> Weekday {
        Weekday.allCases[((value + 5) % 7 + 7) % 7]
    }

    /// Where `weekday` falls in `Calendar`'s weekday symbols, which start
    /// on Sunday: 0 for Sunday through 6 for Saturday.
    public static func symbolIndex(of weekday: Weekday) -> Int {
        (weekdayIndex(weekday) + 1) % 7
    }

    /// Where `weekday` falls in a week that starts on Monday, 0 to 6.
    private static func weekdayIndex(_ weekday: Weekday) -> Int {
        Weekday.allCases.firstIndex(of: weekday) ?? 0
    }
}
