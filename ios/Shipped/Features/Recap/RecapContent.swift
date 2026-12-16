// RecapContent.swift
import Foundation
import SharedKit

/// What the recap and the pages after the goal show, worked out from the
/// day records so the views do no arithmetic. Pure.
struct RecapContent: Equatable {
    /// `nil` only for `RecapContent.unavailable`.
    var day: DayKey?
    /// The recap's lines, in the order they stream past.
    var lines: [RecapLine]
    /// Today's count: the sum of the counted commits' weights.
    var total: Int
    /// When today ends, and the apps lock again.
    var appsOpenUntil: Date?
    /// The pages after the goal, in the board's order. A page is left out
    /// when there isn't enough history for it.
    var pages: [AfterPage]
}

/// One line of the recap.
struct RecapLine: Equatable, Identifiable {
    enum Kind: Equatable {
        /// One commit, with the first line of its message. A commit that
        /// came through the Worker's log has no message: its repo only.
        case commit(repo: String, message: String?)
        /// More of a repo's commits than the recap shows one by one.
        case more(repo: String, commits: Int)
        /// Repos past the ones the recap names, and their commits.
        case otherRepos(repos: Int, commits: Int)
    }

    let id: Int
    let kind: Kind
}

/// One page after the goal.
enum AfterPage: Equatable {
    case streak(StreakPage)
    case finish(FinishPage)
    case week(WeekPage)
    case milestone(MilestonePage)
}

/// "13 days in a row", with this week's days.
struct StreakPage: Equatable {
    enum DayState: Equatable {
        case met, missed, dayOff, upcoming
    }

    struct Day: Equatable {
        /// Noon on the day, for its weekday's name.
        var date: Date
        var state: DayState
    }

    /// The current streak, today included.
    var length: Int
    /// The week's seven days, from the locale's first weekday.
    var week: [Day]
}

/// Today's finish against the usual one for this weekday. Only an earlier
/// finish gets a page: a later one is left out.
struct FinishPage: Equatable {
    /// When today's goal was met.
    var today: Date
    /// When it is usually met on this weekday, on today's date.
    var usual: Date
    /// Noon today, for the weekday's name.
    var weekday: Date
    /// How much earlier than usual, rounded: to the hour from an hour up,
    /// else to 5 minutes.
    var earlierBy: Duration
    /// Each time as a share of the day from midnight, for the bars.
    var todayShare: Double
    var usualShare: Double
}

/// "This week so far".
struct WeekPage: Equatable {
    struct Day: Equatable {
        var date: Date
        /// `nil` for a day after today.
        var commits: Int?
        var isToday: Bool
    }

    /// How this week ranks against earlier ones.
    enum Best: Equatable {
        /// The biggest week since the week starting on that day (noon).
        case since(Date)
        /// Bigger than every earlier week on record.
        case onRecord
        /// Not the biggest, or no earlier week to compare with.
        case none
    }

    var total: Int
    /// The week's seven days, from the locale's first weekday.
    var days: [Day]
    var best: Best
}

/// The next streak milestone.
struct MilestonePage: Equatable {
    var current: Int
    var milestone: Int
    var daysToGo: Int { milestone - current }
}

extension RecapContent {
    /// What shows while today can't be worked out: no lines, no pages.
    static func unavailable(total: Int) -> RecapContent {
        RecapContent(day: nil, lines: [], total: total, appsOpenUntil: nil, pages: [])
    }

    /// The most lines the recap streams; past it, commits are grouped.
    static let maximumLines = 20
    /// The most repos the recap names when it groups.
    static let maximumRepos = 8
    /// The least a finish must beat the usual one by to get its page.
    static let minimumEarlier = 15
    /// The shortest streak that gets the streak and milestone pages: a
    /// first day's streak of 1 says nothing new.
    static let minimumStreak = 2

    /// The recap for today.
    ///
    /// - Parameters:
    ///   - today: Today's record.
    ///   - days: Every day record kept, today's included.
    ///   - counted: Today's count, from `DayProgress`, when it is known;
    ///     otherwise the counted commits' weights are summed.
    ///   - firstWeekday: The locale's first weekday, where the streak and
    ///     week pages start their week.
    ///
    /// The lines are the commits that count (`DayProgress.countedCommits`),
    /// so they match the total; a commit a filter leaves out isn't shown.
    static func make(today: DayRecord, days: [DayRecord], settings: UserSettings, counted: Int?,
                     appsOpenUntil: Date?, timeZone: TimeZone, firstWeekday: Weekday) -> RecapContent {
        let countedCommits = (try? DayProgress.countedCommits(today, settings: settings, timeZone: timeZone)) ?? []
        let commits = countedCommits.map(\.commit)
        let total = counted ?? countedCommits.reduce(0) { $0 + $1.weight }
        let calendar = RecapCalendar(timeZone: timeZone)
        let goal = settings.goal.value
        let statsToday = Stats.Today(day: today.day, counted: total, goal: goal)

        var pages: [AfterPage] = []
        let summary = Streaks.summary(days: days, today: today.day, todayMet: true,
                                      countingDays: settings.countingDays.value)
        let streak = summary.current?.length ?? 0
        let week = Stats.weekSoFar(days: days, today: statsToday, firstWeekday: firstWeekday)
        if streak >= minimumStreak {
            pages.append(.streak(streakPage(length: streak, week: week, today: today.day, calendar: calendar)))
        }
        if let finish = finishPage(today: today, days: days, calendar: calendar) {
            pages.append(.finish(finish))
        }
        if let page = weekPage(week, today: today.day, calendar: calendar) {
            pages.append(.week(page))
        }
        if streak >= minimumStreak, let next = Streaks.nextMilestone(after: streak) {
            pages.append(.milestone(MilestonePage(current: streak, milestone: next)))
        }

        return RecapContent(day: today.day, lines: lines(for: commits), total: total,
                            appsOpenUntil: appsOpenUntil, pages: pages)
    }

    // MARK: Lines

    /// Up to `maximumLines` commits stream one by one, oldest first. Past
    /// that, they are grouped by repo, the repo with most commits first:
    /// each named repo shows its latest commits, as many as fit in an
    /// equal share of the lines, then one line for the rest of its
    /// commits; repos past `maximumRepos` share one last line.
    static func lines(for commits: [CommitRecord]) -> [RecapLine] {
        let ordered = commits.sorted { ($0.receivedAt, $0.id) < ($1.receivedAt, $1.id) }
        var kinds: [RecapLine.Kind] = []
        if ordered.count <= maximumLines {
            kinds = ordered.map { .commit(repo: $0.repo, message: messageLine($0)) }
        } else {
            // Repo names match case-insensitively; each group keeps arrival order.
            let repos = Dictionary(grouping: ordered) { $0.repo.lowercased() }
                .sorted { lhs, rhs in
                    lhs.value.count != rhs.value.count ? lhs.value.count > rhs.value.count : lhs.key < rhs.key
                }
                .map(\.value)
            let named = repos.prefix(maximumRepos)
            let others = repos.dropFirst(maximumRepos)
            let room = maximumLines - (others.isEmpty ? 0 : 1)
            // Each named repo's share of the lines, less one for its "more".
            let perRepo = max(1, room / named.count - 1)
            for group in named {
                let shown = group.suffix(perRepo)
                kinds += shown.map { .commit(repo: $0.repo, message: messageLine($0)) }
                if let latest = group.last, group.count > shown.count {
                    kinds.append(.more(repo: latest.repo, commits: group.count - shown.count))
                }
            }
            if !others.isEmpty {
                kinds.append(.otherRepos(repos: others.count, commits: others.reduce(0) { $0 + $1.count }))
            }
        }
        return kinds.enumerated().map { RecapLine(id: $0.offset, kind: $0.element) }
    }

    private static func messageLine(_ commit: CommitRecord) -> String? {
        guard let line = commit.messageLine?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty else {
            return nil
        }
        return line
    }

    // MARK: Pages

    private static func streakPage(length: Int, week: Stats.WeekSoFar, today: DayKey,
                                   calendar: RecapCalendar) -> StreakPage {
        let days = week.days.map { day -> StreakPage.Day in
            let state: StreakPage.DayState
            if day.day > today {
                state = .upcoming
            } else if day.day == today {
                state = .met
            } else if day.kind == .dayOff || day.kind == .lapsed {
                state = .dayOff
            } else {
                state = day.level.isGoalMet ? .met : .missed
            }
            return StreakPage.Day(date: calendar.noon(day.day), state: state)
        }
        return StreakPage(length: length, week: days)
    }

    private static func finishPage(today: DayRecord, days: [DayRecord], calendar: RecapCalendar) -> FinishPage? {
        guard let metAt = today.goalMetAt,
              let comparison = Stats.compareFinish(goalMetAt: metAt, today: today.day, days: days,
                                                   timeZone: calendar.timeZone),
              -comparison.difference >= minimumEarlier else {
            return nil
        }
        let earlier = -comparison.difference
        let rounded = earlier >= 60 ? (earlier + 30) / 60 * 60 : (earlier + 2) / 5 * 5
        let dayMinutes = 24.0 * 60
        return FinishPage(
            today: metAt,
            usual: calendar.time(minutes: comparison.usual.minutes, on: today.day),
            weekday: calendar.noon(today.day),
            earlierBy: .seconds(rounded * 60),
            todayShare: min(1, Double(comparison.minutes) / dayMinutes),
            usualShare: min(1, Double(comparison.usual.minutes) / dayMinutes)
        )
    }

    /// The week page, once at least two days this week have commits: on
    /// the first, the recap already said it all.
    private static func weekPage(_ week: Stats.WeekSoFar, today: DayKey, calendar: RecapCalendar) -> WeekPage? {
        guard week.days.filter({ ($0.count ?? 0) > 0 }).count >= 2 else { return nil }
        let best: WeekPage.Best
        switch week.best {
        case .bestSince(let weekStart): best = .since(calendar.noon(weekStart))
        case .bestOnRecord: best = .onRecord
        case .notBest, .firstWeek: best = .none
        }
        return WeekPage(
            total: week.total,
            days: week.days.map {
                WeekPage.Day(date: calendar.noon($0.day), commits: $0.day > today ? nil : ($0.count ?? 0),
                             isToday: $0.day == today)
            },
            best: best
        )
    }
}

/// Dates for day keys in the device's time zone.
struct RecapCalendar {
    let timeZone: TimeZone
    private let calendar: Calendar

    init(timeZone: TimeZone) {
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
    }

    func noon(_ day: DayKey) -> Date {
        time(minutes: 12 * 60, on: day)
    }

    /// The clock time `minutes` after midnight at the start of `day`, as
    /// `Stats` counts them: 1530 is 1:30 AM the next morning.
    func time(minutes: Int, on day: DayKey) -> Date {
        let parts = DateComponents(year: day.year, month: day.month, day: day.day + minutes / (24 * 60),
                                   hour: minutes % (24 * 60) / 60, minute: minutes % 60)
        // A day key is always a valid date, and the calendar carries a day
        // past the month's end over; the fallback is unreachable.
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }
}
