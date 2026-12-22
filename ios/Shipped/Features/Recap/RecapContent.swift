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
        /// `beforeFirst` is a day before the first one the app shows: before
        /// Shipped was set up, or before the user started fresh.
        case met, missed, dayOff, beforeFirst, upcoming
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
    ///   - days: Every day record the app shows, today's included. The
    ///     streak page marks nothing on the days before the first.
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
        let goal = settings.goal.value
        let statsToday = Stats.Today(day: today.day, counted: total, goal: goal)

        var pages: [AfterPage] = []
        let summary = Streaks.summary(days: days, today: today.day, todayMet: true,
                                      countingDays: settings.countingDays.value)
        let streak = summary.current?.length ?? 0
        let week = Stats.weekSoFar(days: days, today: statsToday, firstWeekday: firstWeekday)
        if streak >= minimumStreak {
            pages.append(.streak(streakPage(length: streak, week: week, today: today.day, days: days,
                                            timeZone: timeZone)))
        }
        if let finish = finishPage(today: today, days: days, timeZone: timeZone) {
            pages.append(.finish(finish))
        }
        if let page = weekPage(week, today: today.day, timeZone: timeZone) {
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

    private static func streakPage(length: Int, week: Stats.WeekSoFar, today: DayKey, days: [DayRecord],
                                   timeZone: TimeZone) -> StreakPage {
        let firstDay = days.map(\.day).min() ?? today
        let weekDays = week.days.map { day -> StreakPage.Day in
            let state: StreakPage.DayState
            if day.day > today {
                state = .upcoming
            } else if day.day == today {
                state = .met
            } else if day.day < firstDay {
                state = .beforeFirst
            } else if day.kind == .dayOff || day.kind == .lapsed {
                state = .dayOff
            } else {
                state = day.level.isGoalMet ? .met : .missed
            }
            return StreakPage.Day(date: day.day.noon(in: timeZone), state: state)
        }
        return StreakPage(length: length, week: weekDays)
    }

    private static func finishPage(today: DayRecord, days: [DayRecord], timeZone: TimeZone) -> FinishPage? {
        guard let metAt = today.goalMetAt,
              let comparison = Stats.compareFinish(goalMetAt: metAt, today: today.day, days: days,
                                                   timeZone: timeZone),
              -comparison.difference >= minimumEarlier else {
            return nil
        }
        let earlier = -comparison.difference
        let rounded = earlier >= 60 ? (earlier + 30) / 60 * 60 : (earlier + 2) / 5 * 5
        let dayMinutes = 24.0 * 60
        return FinishPage(
            today: metAt,
            usual: today.day.time(minutesAfterMidnight: comparison.usual.minutes, in: timeZone),
            weekday: today.day.noon(in: timeZone),
            earlierBy: .seconds(rounded * 60),
            todayShare: min(1, Double(comparison.minutes) / dayMinutes),
            usualShare: min(1, Double(comparison.usual.minutes) / dayMinutes)
        )
    }

    /// The week page, once at least two days this week have commits: on
    /// the first, the recap already said it all.
    private static func weekPage(_ week: Stats.WeekSoFar, today: DayKey, timeZone: TimeZone) -> WeekPage? {
        guard week.days.filter({ ($0.count ?? 0) > 0 }).count >= 2 else { return nil }
        let best: WeekPage.Best
        switch week.best {
        case .bestSince(let weekStart): best = .since(weekStart.noon(in: timeZone))
        case .bestOnRecord: best = .onRecord
        case .notBest, .firstWeek: best = .none
        }
        return WeekPage(
            total: week.total,
            days: week.days.map {
                WeekPage.Day(date: $0.day.noon(in: timeZone), commits: $0.day > today ? nil : ($0.count ?? 0),
                             isToday: $0.day == today)
            },
            best: best
        )
    }
}
