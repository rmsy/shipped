// StatsFinish.swift
import Foundation

extension Stats {
    /// When the goal is usually met on a weekday.
    public struct UsualFinish: Equatable, Sendable {
        public var weekday: Weekday
        /// The median, in minutes after midnight at the start of the day. A
        /// goal met after midnight, before the day ended, is past 1440.
        public var minutes: Int
        /// How many days the median is over.
        public var samples: Int

        public init(weekday: Weekday, minutes: Int, samples: Int) {
            self.weekday = weekday
            self.minutes = minutes
            self.samples = samples
        }
    }

    /// Today's finish against the usual one.
    public struct FinishComparison: Equatable, Sendable {
        public var usual: UsualFinish
        /// When today's goal was met, in the same minutes as `usual`.
        public var minutes: Int

        public init(usual: UsualFinish, minutes: Int) {
            self.usual = usual
            self.minutes = minutes
        }

        /// Minutes later than usual; below 0 is earlier.
        public var difference: Int { minutes - usual.minutes }
    }

    /// The median time the goal was met on `weekday`, over the 8 weeks
    /// before today: closed counting days with a `goalMetAt`, read in
    /// `timeZone`. `nil` with fewer than `minimumFinishSamples` such days.
    public static func usualFinish(on weekday: Weekday, days: [DayRecord], today: DayKey,
                                   timeZone: TimeZone) -> UsualFinish? {
        let history = StatsHistory(days)
        let todayNumber = today.dayNumber
        var samples: [Int] = []
        for number in (todayNumber - finishWeeks * 7)..<todayNumber {
            guard let record = history.record(number), record.close?.kind == .counting,
                  let metAt = record.goalMetAt, record.day.weekday == weekday,
                  let minutes = minutesIntoDay(of: metAt, on: record.day, timeZone: timeZone) else {
                continue
            }
            samples.append(minutes)
        }
        guard samples.count >= minimumFinishSamples else { return nil }
        samples.sort()
        let middle = samples.count / 2
        let median = samples.count.isMultiple(of: 2) ? (samples[middle - 1] + samples[middle]) / 2 : samples[middle]
        return UsualFinish(weekday: weekday, minutes: median, samples: samples.count)
    }

    /// How today's finish, `goalMetAt`, compares with the usual one for
    /// today's weekday. `nil` when there is no usual finish yet.
    public static func compareFinish(goalMetAt: Date, today: DayKey, days: [DayRecord],
                                     timeZone: TimeZone) -> FinishComparison? {
        guard let usual = usualFinish(on: today.weekday, days: days, today: today,
                                      timeZone: timeZone),
              let minutes = minutesIntoDay(of: goalMetAt, on: today, timeZone: timeZone) else {
            return nil
        }
        return FinishComparison(usual: usual, minutes: minutes)
    }

    /// Where a time falls on a day: minutes after midnight at the start of
    /// `day`, in `timeZone`. A time after midnight but before the day ended
    /// is past 1440, so 1:30 AM the next morning is 1530.
    static func minutesIntoDay(of time: Date, on day: DayKey, timeZone: TimeZone) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
        guard let year = parts.year, let month = parts.month, let date = parts.day,
              let hour = parts.hour, let minute = parts.minute,
              let local = DayKey(year: year, month: month, day: date) else {
            return nil
        }
        return day.days(to: local) * 24 * 60 + hour * 60 + minute
    }
}
