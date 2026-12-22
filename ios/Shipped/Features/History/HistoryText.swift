// HistoryText.swift
// Every word History shows or reads out, from the History catalog. All of
// it is placeholder copy until Isaac approves it (#129).
import Foundation
import SharedKit

enum HistoryText {
    /// "Thursday, December 17", or without the weekday "December 14", in
    /// the user's locale.
    static func date(_ key: DayKey, timeZone: TimeZone, locale: Locale, weekday: Bool = true) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: timeZone).month(.wide).day()
        return key.noon(in: timeZone).formatted(weekday ? style.weekday(.wide) : style)
    }

    static var today: String {
        String(localized: "Today", table: "History", comment: "History, above the count: the selected day is today.")
    }

    /// Above the count: "Today", or the day's date.
    static func title(_ day: HistoryDay, timeZone: TimeZone, locale: Locale) -> String {
        day.isToday ? today : date(day.day, timeZone: timeZone, locale: locale)
    }

    /// The longest title a day can have: the longest weekday in the longest
    /// month. No other title takes more lines, at any width or text size.
    static func longestTitle(timeZone: TimeZone, locale: Locale) -> String {
        let titles = (1...12).flatMap { month in
            // Every weekday, on a day of two digits.
            (22...28).compactMap { DayKey(year: 2026, month: month, day: $0) }
                .map { date($0, timeZone: timeZone, locale: locale) }
        }
        return titles.max { $0.count < $1.count } ?? today
    }

    /// Beside the count's number: "of 5 commits" on a day with a goal,
    /// "commits" on one without.
    static func unit(_ day: HistoryDay, count: Int) -> String {
        if let goal = day.countingGoal {
            return String(localized: "of \(goal) commits", table: "History",
                          comment: "History, beside the selected day's count: '3' of 5 commits. The number is that day's goal.")
        }
        // The number is drawn beside this, not in it, and a plural variation
        // must contain its number, so this is two strings, as Xcode advises.
        if count == 1 {
            return String(localized: "commit", table: "History",
                          comment: "History, beside a count of 1 on a day off or a lapsed day: '1' commit.")
        }
        return String(localized: "commits", table: "History",
                      comment: "History, beside a count other than 1 on a day off or a lapsed day: '3' commits.")
    }

    /// How the day went: "Goal met", "2 short", "Day off"; `nil` for a day
    /// that can't be selected.
    static func status(_ day: HistoryDay) -> String? {
        switch day.kind {
        case .upcoming, .beforeInstall:
            return nil
        case .unrecorded:
            return String(localized: "No record", table: "History",
                          comment: "History: a past day the app has no record of.")
        case .dayOff:
            return String(localized: "Day off", table: "History",
                          comment: "History: a day the user doesn't count.")
        case .lapsed:
            return String(localized: "Not counted", table: "History",
                          comment: "History: a day when the subscription had lapsed.")
        case .counting:
            if day.isGoalMet {
                return String(localized: "Goal met", table: "History",
                              comment: "History: the selected day met its goal.")
            }
            guard let short = day.shortBy else { return nil }
            if day.isToday {
                return String(localized: "\(short) to go", table: "History",
                              comment: "History: commits still needed today, as '2 to go'.")
            }
            return String(localized: "\(short) short", table: "History",
                          comment: "History: how many commits a past day missed its goal by, as '2 short'.")
        }
    }

    /// The count for VoiceOver: "3 of 5 commits", or "3 commits".
    static func count(_ day: HistoryDay) -> String? {
        guard let count = day.count else { return nil }
        if let goal = day.countingGoal {
            return String(localized: "\(count) of \(goal) commits", table: "History",
                          comment: "VoiceOver on History: a day's count against its goal.")
        }
        return String(localized: "\(count) commits", table: "History",
                      comment: "VoiceOver on History: a day's count, on a day with no goal.")
    }

    /// One sentence for a day: "Today, Thursday, December 17, 3 of 5
    /// commits, 2 to go".
    static func sentence(_ day: HistoryDay, timeZone: TimeZone, locale: Locale) -> String {
        let parts = [day.isToday ? today : nil, date(day.day, timeZone: timeZone, locale: locale), count(day), status(day)]
        return parts.compactMap { $0 }.formatted(.list(type: .and, width: .narrow).locale(locale))
    }

    /// A week for VoiceOver: "Week of December 14: goal met on 4 of 5 days".
    static func weekSummary(_ week: HistoryWeek, timeZone: TimeZone, locale: Locale) -> String {
        let start = date(week.start, timeZone: timeZone, locale: locale, weekday: false)
        let counting = week.countingDays.count
        guard counting > 0 else {
            return String(localized: "Week of \(start): no counting days", table: "History",
                          comment: "VoiceOver on History: a week with no day that needed its goal. The value is its first day, as 'December 14'.")
        }
        return String(localized: "Week of \(start): goal met on \(week.metDays) of \(counting) days", table: "History",
                      comment: "VoiceOver on History: a week of the grid. The first value is its first day, as 'December 14'.")
    }

    /// The whole grid, for the chart's summary.
    static func summary(_ weeks: [HistoryWeek]) -> String {
        let counting = weeks.reduce(0) { $0 + $1.countingDays.count }
        let met = weeks.reduce(0) { $0 + $1.metDays }
        return String(localized: "Goal met on \(met) of \(counting) days", table: "History",
                      comment: "VoiceOver on History: the chart's summary, how many counting days met the goal.")
    }

    static var chartTitle: String {
        String(localized: "Commits each day", table: "History", comment: "VoiceOver on History: the grid's name as a chart.")
    }

    static var dayAxis: String {
        String(localized: "Day", table: "History", comment: "VoiceOver on History: the chart's axis of days.")
    }

    static var commitsAxis: String {
        String(localized: "Commits", table: "History", comment: "VoiceOver on History: the chart's axis of commits, and its one series.")
    }

    static var welcome: String {
        String(localized: "Every day you ship lands here.", table: "History",
               comment: "History in a new user's first week, above the grid.")
    }
}
