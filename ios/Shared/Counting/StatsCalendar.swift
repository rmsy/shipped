// StatsCalendar.swift
import Foundation

/// Day arithmetic for `Stats`: whole days on the proleptic Gregorian
/// calendar, with no clock and no time zone. A day is numbered by how many
/// days it falls after 1970-01-01.
enum StatsCalendar {
    /// Days after 1970-01-01 (negative before it).
    static func number(_ key: DayKey) -> Int {
        // Howard Hinnant's days_from_civil.
        let year = key.month <= 2 ? key.year - 1 : key.year
        let era = (year >= 0 ? year : year - 399) / 400
        let yearOfEra = year - era * 400
        let dayOfYear = (153 * (key.month + (key.month > 2 ? -3 : 9)) + 2) / 5 + key.day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The day with that number, or `nil` outside the years `DayKey` allows.
    static func key(_ number: Int) -> DayKey? {
        // Howard Hinnant's civil_from_days.
        let shifted = number + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthIndex = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
        let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return DayKey(year: year, month: month, day: day)
    }

    /// Where the day falls in its week: 0 for Monday through 6 for Sunday.
    private static func weekdayIndex(_ number: Int) -> Int {
        // 1970-01-01 was a Thursday, the fourth day of a week that starts on Monday.
        ((number + 3) % 7 + 7) % 7
    }

    /// The day of the week the day starts on.
    static func weekday(_ number: Int) -> Weekday {
        Weekday.allCases[weekdayIndex(number)]
    }

    static func weekday(_ key: DayKey) -> Weekday {
        weekday(number(key))
    }

    /// The number of the Monday that starts the day's week.
    static func weekStart(_ number: Int) -> Int {
        number - weekdayIndex(number)
    }

    /// Where a time falls on a day: minutes after midnight at the start of
    /// `day`, in `timeZone`. A time after midnight but before the day ended
    /// is past 1440, so 1:30 AM the next morning is 1530.
    static func minutes(of time: Date, on day: DayKey, timeZone: TimeZone) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
        guard let year = parts.year, let month = parts.month, let date = parts.day,
              let hour = parts.hour, let minute = parts.minute,
              let local = DayKey(year: year, month: month, day: date) else {
            return nil
        }
        return (number(local) - number(day)) * 24 * 60 + hour * 60 + minute
    }
}
