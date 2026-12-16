// DayBoundary.swift
import Foundation

/// A day of Shipped's calendar and when it starts and ends.
public struct DayInterval: Equatable, Sendable {
    public var day: DayKey
    public var start: Date
    public var end: Date

    public init(day: DayKey, start: Date, end: Date) {
        self.day = day
        self.start = start
        self.end = end
    }

    /// Whether `time` falls in the day: from its start, up to but not
    /// including its end.
    public func contains(_ time: Date) -> Bool { start <= time && time < end }
}

/// A time or day outside the years `DayKey` can name (1 to 9999).
public struct DayOutOfRange: Error, Equatable, Sendable {}

/// Which day a time belongs to: a day runs from day end to day end, in the
/// time zone passed in. Pure: nothing here reads a clock or the phone's
/// zone, so when the zone changes, calling again with the new zone works the
/// day out again from it.
///
/// On a daylight saving change a day is 23 or 25 hours long. A day end the
/// clock skips (2:30 AM when 2:00 jumps to 3:00) happens at the jump, the
/// first moment the clock shows that time or later. A day end the clock
/// shows twice (1:30 AM when 2:00 falls back to 1:00) happens the first
/// time.
public enum DayBoundary {
    /// The day `time` belongs to, and when that day starts and ends.
    public static func day(containing time: Date, dayEnd: DayEnd, timeZone: TimeZone) throws -> DayInterval {
        let wall = time.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: time))
        // Checked before converting, since a Double too large for an Int
        // would trap.
        let days = (wall / secondsPerDay).rounded(.down)
        guard days.isFinite, Double(firstDayNumber - 1)...Double(lastDayNumber + 1) ~= days else {
            throw DayOutOfRange()
        }
        var number = Int(days)
        var start = try self.start(ofDayNumber: number, dayEnd: dayEnd, timeZone: timeZone)
        while time < start {
            number -= 1
            start = try self.start(ofDayNumber: number, dayEnd: dayEnd, timeZone: timeZone)
        }
        var end = try self.start(ofDayNumber: number + 1, dayEnd: dayEnd, timeZone: timeZone)
        while time >= end {
            number += 1
            start = end
            end = try self.start(ofDayNumber: number + 1, dayEnd: dayEnd, timeZone: timeZone)
        }
        return DayInterval(day: try key(number), start: start, end: end)
    }

    /// When `day` starts and ends.
    public static func interval(of day: DayKey, dayEnd: DayEnd, timeZone: TimeZone) throws -> DayInterval {
        let number = day.dayNumber
        return DayInterval(day: day,
                           start: try start(ofDayNumber: number, dayEnd: dayEnd, timeZone: timeZone),
                           end: try start(ofDayNumber: number + 1, dayEnd: dayEnd, timeZone: timeZone))
    }

    // MARK: Private

    private static let secondsPerDay: Double = 86_400
    /// 0001-01-01 and 9999-12-31, the first and last days `DayKey` can name.
    private static let firstDayNumber = -719_162
    private static let lastDayNumber = 2_932_896

    private static func key(_ dayNumber: Int) throws -> DayKey {
        guard let key = DayKey(dayNumber: dayNumber) else { throw DayOutOfRange() }
        return key
    }

    /// The moment the day numbered `dayNumber` starts: the day end on its
    /// date, in `timeZone`.
    private static func start(ofDayNumber dayNumber: Int, dayEnd: DayEnd, timeZone: TimeZone) throws -> Date {
        _ = try key(dayNumber)
        // The day end's wall-clock time, as if the zone were UTC.
        let wall = Double(dayNumber) * secondsPerDay + Double(dayEnd.minutesAfterMidnight * 60)
        func offset(_ seconds: Double) -> Int {
            timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: seconds))
        }
        // The zone's offsets a day either side cover any change near the
        // day end.
        let before = offset(wall - secondsPerDay)
        let after = offset(wall + secondsPerDay)
        let candidates = Set([before, after])
            .map { wall - Double($0) }
            .filter { wall - $0 == Double(offset($0)) }
        if let first = candidates.min() {
            // Shown twice when there are two: take the first.
            return Date(timeIntervalSince1970: first)
        }
        // Skipped: the clock jumps over the day end. It happens at the jump,
        // the first second that has the later offset.
        // The offset went up, so this is earlier than `high`.
        var low = wall - Double(after)
        var high = wall - Double(before)
        while high - low > 1 {
            let middle = ((low + high) / 2).rounded(.down)
            if offset(middle) == after { high = middle } else { low = middle }
        }
        return Date(timeIntervalSince1970: high)
    }
}

extension DayKey {
    /// Days since 1970-01-01, which is day 0.
    var dayNumber: Int {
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
    init?(dayNumber: Int) {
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

    /// The day of the week of the date the day starts on.
    public var weekday: Weekday {
        // 1970-01-01 was a Thursday.
        let index = ((dayNumber + 3) % 7 + 7) % 7
        return Weekday.allCases[index]
    }
}
