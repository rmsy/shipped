// DayMath.swift
import Foundation

// Whole-day arithmetic on `DayKey`, for every module that works in days:
// the day before or after, the days between two days, the weekday and the
// day that starts a week. A day is a date on the proleptic Gregorian
// calendar, numbered by how many days it falls after 1970-01-01, so nothing
// here reads a clock or a time zone. Which day a time belongs to is
// `DayBoundary`'s job.

extension DayKey {
    /// Days since 1970-01-01, which is day 0; negative before it.
    public var dayNumber: Int {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let monthFromMarch = (month + 9) % 12
        let dayOfYear = (153 * monthFromMarch + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The day `dayNumber` days after 1970-01-01, or `nil` outside the years
    /// 1 to 9999.
    public init?(dayNumber: Int) {
        // Howard Hinnant's civil_from_days.
        let z = dayNumber + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthFromMarch = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1
        let month = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        self.init(year: year, month: month, day: day)
    }

    /// The day `days` later, or earlier when negative; `nil` outside the
    /// years 1 to 9999.
    public func adding(days: Int) -> DayKey? { DayKey(dayNumber: dayNumber + days) }

    /// Whole days from this day to `other`; negative when `other` is earlier.
    public func days(to other: DayKey) -> Int { other.dayNumber - dayNumber }

    /// The day of the week of the date the day starts on.
    public var weekday: Weekday { Weekday(dayNumber: dayNumber) }

    /// The day that starts this day's week, for weeks that start on
    /// `firstWeekday`; `nil` when that day is before the year 1.
    public func weekStart(firstWeekday: Weekday) -> DayKey? {
        DayKey(dayNumber: Self.weekStart(ofDayNumber: dayNumber, firstWeekday: firstWeekday))
    }

    /// The number of the day that starts the week of the day numbered
    /// `dayNumber`, for weeks that start on `firstWeekday`.
    static func weekStart(ofDayNumber dayNumber: Int, firstWeekday: Weekday) -> Int {
        dayNumber - (Weekday.mondayIndex(ofDayNumber: dayNumber) - firstWeekday.mondayIndex + 7) % 7
    }
}

extension Weekday {
    /// The weekday of the day numbered `dayNumber` (see `DayKey.dayNumber`).
    init(dayNumber: Int) {
        self = Self.allCases[Self.mondayIndex(ofDayNumber: dayNumber)]
    }

    /// The weekday `Calendar` numbers `calendarWeekday`, where 1 is Sunday
    /// and 7 is Saturday; `nil` outside 1 to 7.
    public init?(calendarWeekday: Int) {
        guard (1...7).contains(calendarWeekday) else { return nil }
        // Calendar's Sunday, 1, is the last of `allCases`.
        self = Self.allCases[(calendarWeekday + 5) % 7]
    }

    /// How many days this weekday comes after `first`, 0 to 6: where it
    /// falls in a week that starts on `first`.
    public func days(after first: Weekday) -> Int {
        (mondayIndex - first.mondayIndex + 7) % 7
    }

    /// Where the weekday falls in a week that starts on Monday, as
    /// `allCases` does: 0 for Monday through 6 for Sunday.
    fileprivate var mondayIndex: Int {
        switch self {
        case .monday: return 0
        case .tuesday: return 1
        case .wednesday: return 2
        case .thursday: return 3
        case .friday: return 4
        case .saturday: return 5
        case .sunday: return 6
        }
    }

    fileprivate static func mondayIndex(ofDayNumber dayNumber: Int) -> Int {
        // 1970-01-01 was a Thursday.
        ((dayNumber + 3) % 7 + 7) % 7
    }
}
