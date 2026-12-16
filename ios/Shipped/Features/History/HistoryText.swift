// HistoryText.swift
// Every word History shows or reads out, from the History catalog. All of
// it is placeholder copy until Isaac approves it (#129).
import Foundation
import SharedKit

enum HistoryText {
    /// "Thursday, December 17", in the user's locale.
    static func date(_ key: DayKey, timeZone: TimeZone, locale: Locale) -> String {
        guard let date = HistoryCalendar.date(of: key, in: timeZone) else { return key.rawValue }
        return date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide).month(.wide).day())
    }

    /// "December 14", for a week's summary.
    static func shortDate(_ key: DayKey, timeZone: TimeZone, locale: Locale) -> String {
        guard let date = HistoryCalendar.date(of: key, in: timeZone) else { return key.rawValue }
        return date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).month(.wide).day())
    }

    /// Above the count: "Today", or the day's date.
    static func title(_ day: HistoryDay, timeZone: TimeZone, locale: Locale) -> String {
        guard day.isToday else { return date(day.day, timeZone: timeZone, locale: locale) }
        return String(localized: "Today", table: "History", comment: "History, above the count: the selected day is today.")
    }

    /// Beside the count's number: "of 5 commits" on a day with a goal,
    /// "commits" on one without.
    static func unit(_ day: HistoryDay, count: Int) -> String {
        if let goal = day.goal {
            return String(localized: "of \(goal) commits", table: "History",
                          comment: "History, beside the selected day's count: '3' of 5 commits. The number is that day's goal.")
        }
        return String(localized: "commits after \(count)", table: "History",
                      comment: "History, beside the count of a day off or a lapsed day: '3' commits. The number is the count, shown before it, not here.")
    }

    /// How the day went: "Goal met", "2 short", "Day off".
    static func status(_ day: HistoryDay) -> String? {
        switch day.kind {
        case .upcoming:
            return nil
        case .beforeInstall:
            return String(localized: "Before Shipped", table: "History",
                          comment: "History: a day before the user started using the app.")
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
        if let goal = day.goal {
            return String(localized: "\(count) of \(goal) commits", table: "History",
                          comment: "VoiceOver on History: a day's count against its goal.")
        }
        return String(localized: "\(count) commits", table: "History",
                      comment: "VoiceOver on History: a day's count, on a day with no goal.")
    }

    /// One sentence for a day: "Today, Thursday, December 17, 3 of 5
    /// commits, 2 to go".
    static func sentence(_ day: HistoryDay, timeZone: TimeZone, locale: Locale) -> String {
        let today = day.isToday
            ? String(localized: "Today", table: "History", comment: "History, above the count: the selected day is today.")
            : nil
        let parts = [today, date(day.day, timeZone: timeZone, locale: locale), count(day), status(day)]
        return parts.compactMap { $0 }.formatted(.list(type: .unit, width: .standard).locale(locale))
    }

    /// A week for VoiceOver: "Week of December 14: goal met on 4 of 5 days".
    static func weekSummary(_ week: HistoryWeek, timeZone: TimeZone, locale: Locale) -> String {
        let start = shortDate(week.start, timeZone: timeZone, locale: locale)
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
