// ShareFacts.swift
import Foundation
import SharedKit

/// The three pieces of share art, in the order the picker shows them.
enum ShareCard: String, CaseIterable, Identifiable, Sendable {
    case streak, day, year

    var id: Self { self }
}

/// What the share art says. Only numbers and dates: no repo name, commit
/// message or username is ever held here, so none can reach the image.
struct ShareFacts: Equatable, Sendable {
    struct Day: Equatable, Sendable {
        var day: DayKey
        var isToday: Bool
        var commits: Int
        var repos: Int
    }

    struct Year: Equatable, Sendable {
        var year: Int
        var commits: Int
        /// The grid's cells, a column of 7 days per week, oldest week first.
        /// Days outside the year or after today are empty.
        var cells: [HistoryLevel]
    }

    /// The current streak; 0 when there is none.
    var streak: Int
    var day: Day?
    var year: Year?

    static let none = ShareFacts(streak: 0, day: nil, year: nil)

    /// How many weeks the year card's grid shows, as on the board.
    static let gridWeeks = 26

    /// The cards that have something to show.
    var cards: [ShareCard] {
        ShareCard.allCases.filter { card in
            switch card {
            case .streak: return streak > 0
            case .day: return day != nil
            case .year: return year != nil
            }
        }
    }

    /// The card to show: `preferred` if it has data, or the first that
    /// does.
    func card(preferring preferred: ShareCard) -> ShareCard? {
        let available = cards
        return available.contains(preferred) ? preferred : available.first
    }
}

extension ShareSubject {
    /// The card Share opens on.
    var card: ShareCard {
        switch self {
        case .streak: return .streak
        case .day: return .day
        case .year: return .year
        }
    }
}

extension ShareFacts {
    /// Works out the art for `subject` from the day records.
    ///
    /// - Parameters:
    ///   - today: The day it is and its progress so far.
    ///   - streak: The current streak, as `AppModel` has it.
    ///   - firstWeekday: The locale's first day of the week, where each
    ///     column of the year grid starts.
    ///   - settings: The settings in effect now, which decide which of the
    ///     day's commits counted and so which repos the day card names.
    ///   - timeZone: The time zone the day is in.
    static func make(subject: ShareSubject, days: [DayRecord], today: Stats.Today, streak: Int,
                     firstWeekday: Weekday, settings: UserSettings, timeZone: TimeZone) -> ShareFacts {
        var dayKey = today.day
        var yearNumber = today.day.year
        switch subject {
        case .day(let key): dayKey = key
        case .year(let year): yearNumber = year
        case .streak: break
        }
        return ShareFacts(
            streak: max(streak, 0),
            day: day(dayKey, days: days, today: today, settings: settings, timeZone: timeZone),
            year: year(yearNumber, days: days, today: today, firstWeekday: firstWeekday)
        )
    }

    private static func day(_ key: DayKey, days: [DayRecord], today: Stats.Today,
                            settings: UserSettings, timeZone: TimeZone) -> Day? {
        guard let commits = Stats.grid(days: days, from: key, through: key, today: today).first?.count,
              commits > 0 else { return nil }
        // The repos of the commits that count on this day, by the same rule
        // as its count: a filtered-out repo, or a commit that counts on the
        // other day it is filed in, is left out.
        let counted = days.first { $0.day == key }
            .flatMap { try? DayProgress.countedCommits($0, settings: settings, timeZone: timeZone) } ?? []
        let repos = Set(counted.map { $0.commit.repo.lowercased() }).count
        // A day that has ended keeps the count it ended with, but its close
        // holds no repos, so they follow the settings now. Kept between 1
        // and the count, so a later settings change never shows more repos
        // than commits, or none.
        return Day(day: key, isToday: key == today.day, commits: commits, repos: min(max(repos, 1), commits))
    }

    /// The year's total, and its last 26 weeks as a grid: from the start of
    /// the week 25 weeks before the one with the year's last day so far.
    private static func year(_ year: Int, days: [DayRecord], today: Stats.Today, firstWeekday: Weekday) -> Year? {
        guard let first = DayKey(year: year, month: 1, day: 1),
              let december31 = DayKey(year: year, month: 12, day: 31) else { return nil }
        let last = min(december31, today.day)
        let weekday = ShareDayMath.daysSinceWeekStart(last, firstWeekday: firstWeekday)
        guard first <= last,
              let gridStart = ShareDayMath.adding(-weekday - 7 * (gridWeeks - 1), to: last),
              let gridEnd = ShareDayMath.adding(6 - weekday, to: last) else { return nil }

        // One pass over the grid and the rest of the year before it.
        let grid = Stats.grid(days: days, from: min(first, gridStart), through: gridEnd, today: today)
        let thisYear = grid.filter { $0.day >= first && $0.day <= last }
        let total = thisYear.reduce(0) { $0 + ($1.count ?? 0) }
        guard total > 0 else { return nil }
        let cells = grid.suffix(gridWeeks * 7).map { cell in
            cell.day >= first && cell.day <= last ? cell.level : .empty
        }
        return Year(year: year, commits: total, cells: cells)
    }
}

/// Calendar arithmetic on day keys, which name dates, not moments, so it is
/// done in UTC.
enum ShareDayMath {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    static func adding(_ days: Int, to key: DayKey) -> DayKey? {
        guard let date = calendar.date(from: DateComponents(year: key.year, month: key.month, day: key.day)),
              let moved = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: moved)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return DayKey(year: year, month: month, day: day)
    }

    static func weekday(_ key: DayKey) -> Weekday? {
        guard let date = calendar.date(from: DateComponents(year: key.year, month: key.month, day: key.day)) else {
            return nil
        }
        return weekday(calendarWeekday: calendar.component(.weekday, from: date))
    }

    /// `Calendar`'s weekday number (1 is Sunday) as a `Weekday`.
    static func weekday(calendarWeekday: Int) -> Weekday? {
        let order: [Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return order.indices.contains(calendarWeekday - 1) ? order[calendarWeekday - 1] : nil
    }

    /// How many days `key` is after the start of its week.
    static func daysSinceWeekStart(_ key: DayKey, firstWeekday: Weekday) -> Int {
        let order = Weekday.allCases
        guard let weekday = weekday(key), let day = order.firstIndex(of: weekday),
              let first = order.firstIndex(of: firstWeekday) else { return 0 }
        return (day - first + 7) % 7
    }

    /// Noon on `key` in `timeZone`, for showing the date.
    static func date(of key: DayKey, in timeZone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: key.year, month: key.month, day: key.day, hour: 12))
    }
}
