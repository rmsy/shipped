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
        guard var number = clock(at: time, in: timeZone)?.dayNumber else { throw DayOutOfRange() }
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

    /// What the clock in `timeZone` shows at `time`: the number of its
    /// date, counted as `DayKey.dayNumber` counts, and the seconds since that
    /// date's midnight on the clock (0 up to 86,400). `nil` for a time
    /// further than a day outside the years `DayKey` can name; a day past
    /// either end is allowed, since a day end can carry a time over into
    /// the calendar. The reverse of `DayKey.time(minutesAfterMidnight:in:)`.
    ///
    /// A time the clock shows twice reads the same both times: 1:30 AM on
    /// the night clocks fall back is 5,400 seconds after midnight whether it
    /// is the first 1:30 or the second.
    public static func clock(at time: Date, in timeZone: TimeZone) -> (dayNumber: Int, seconds: Double)? {
        let wall = time.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: time))
        // Checked before converting, since a Double too large for an Int
        // would trap.
        let days = (wall / secondsPerDay).rounded(.down)
        guard days.isFinite, Double(firstDayNumber - 1)...Double(lastDayNumber + 1) ~= days else {
            return nil
        }
        return (Int(days), wall - days * secondsPerDay)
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
        return time(minutesAfterMidnight: dayEnd.minutesAfterMidnight, onDayNumber: dayNumber, timeZone: timeZone)
    }

    /// The moment the clock in `timeZone` shows `minutes` after midnight on
    /// the date numbered `dayNumber`. A time the clock skips happens at the
    /// jump; a time it shows twice, the first time.
    fileprivate static func time(minutesAfterMidnight minutes: Int, onDayNumber dayNumber: Int,
                                 timeZone: TimeZone) -> Date {
        // The wall-clock time, as if the zone were UTC.
        let wall = Double(dayNumber) * secondsPerDay + Double(minutes) * 60
        func offset(_ seconds: Double) -> Int {
            timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: seconds))
        }
        // The zone's offsets a day either side cover any change near the
        // time.
        let before = offset(wall - secondsPerDay)
        let after = offset(wall + secondsPerDay)
        let candidates = Set([before, after])
            .map { wall - Double($0) }
            .filter { wall - $0 == Double(offset($0)) }
        if let first = candidates.min() {
            // Shown twice when there are two: take the first.
            return Date(timeIntervalSince1970: first)
        }
        // Skipped: the clock jumps over the time. It happens at the jump,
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
    /// The date the clock in `timeZone` shows at `time`: a calendar date,
    /// from midnight to midnight, not Shipped's day from day end to day end
    /// (for that, `DayBoundary.day(containing:dayEnd:timeZone:)`). On a date
    /// whose midnight the zone skips, the date starts at the jump; a date
    /// the zone skips whole is never the answer. `nil` outside the years
    /// 1 to 9999. The reverse of `noon(in:)`.
    public init?(containing time: Date, in timeZone: TimeZone) {
        guard let clock = DayBoundary.clock(at: time, in: timeZone) else { return nil }
        self.init(dayNumber: clock.dayNumber)
    }

    /// Noon on this date in `timeZone`, the moment to format when showing
    /// the date: a day that runs past midnight is still named by the date it
    /// started on, and noon is clear of the midnight some zones skip. On a
    /// date a zone skips whole (Samoa's December 30, 2011), the moment the
    /// clock jumped over it.
    public func noon(in timeZone: TimeZone) -> Date {
        time(minutesAfterMidnight: 12 * 60, in: timeZone)
    }

    /// The moment the clock in `timeZone` shows `minutes` after midnight at
    /// the start of this date, counted as `Stats` counts a finish: 1530 is
    /// 1:30 AM the next morning. A time the clock skips (2:30 AM when 2:00
    /// jumps to 3:00) happens at the jump; a time it shows twice (1:30 AM
    /// when 2:00 falls back to 1:00), the first time. The reverse of
    /// `DayBoundary.clock(at:in:)`, apart from the skipped times.
    public func time(minutesAfterMidnight minutes: Int, in timeZone: TimeZone) -> Date {
        DayBoundary.time(minutesAfterMidnight: minutes, onDayNumber: dayNumber, timeZone: timeZone)
    }
}
