// StatsTotals.swift
import Foundation

extension Stats {
    // MARK: - Grid

    /// One day of the grid.
    public struct GridDay: Equatable, Sendable {
        public var day: DayKey
        /// The day's count; `nil` for a day after today, or a past day with
        /// no closed record.
        public var count: Int?
        /// The goal that day: the closed day's own, or today's.
        public var goal: Int?
        /// How a past day ended; `nil` for today and for days with no count.
        public var kind: DayKind?

        public init(day: DayKey, count: Int? = nil, goal: Int? = nil, kind: DayKind? = nil) {
            self.day = day
            self.count = count
            self.goal = goal
            self.kind = kind
        }

        /// The cell's level, 0 to 4, against that day's goal.
        public var level: HistoryLevel {
            guard let count, let goal else { return .empty }
            return HistoryLevel(commits: count, goal: goal)
        }
    }

    /// Each day from `from` through `through`, oldest first. Empty when
    /// `from` is after `through`.
    public static func grid(days: [DayRecord], from: DayKey, through: DayKey, today: Today) -> [GridDay] {
        grid(StatsHistory(days), from: from.dayNumber, through: through.dayNumber,
             today: today)
    }

    static func grid(_ history: StatsHistory, from: Int, through: Int, today: Today) -> [GridDay] {
        guard from <= through else { return [] }
        let todayNumber = today.day.dayNumber
        return (from...through).compactMap { number in
            guard let key = DayKey(dayNumber: number) else { return nil }
            if number == todayNumber {
                return GridDay(day: key, count: today.counted, goal: today.goal)
            }
            guard number < todayNumber, let close = history.close(number) else { return GridDay(day: key) }
            return GridDay(day: key, count: close.counted, goal: close.goal, kind: close.kind)
        }
    }

    // MARK: - This week

    /// How this week so far ranks against earlier weeks.
    public enum BestWeek: Equatable, Sendable {
        /// Last week was at least as big, or nothing is shipped this week yet.
        case notBest
        /// The biggest week since the week starting on this Monday, the most
        /// recent one that was at least as big.
        case bestSince(DayKey)
        /// Bigger than every earlier week on record.
        case bestOnRecord
        /// No earlier week on record to compare with.
        case firstWeek
    }

    /// The week (Monday to Sunday) that today is in.
    public struct WeekSoFar: Equatable, Sendable {
        /// The week's seven days, from its first weekday; days after today
        /// have no count.
        public var days: [GridDay]
        /// Every commit counted this week, days off included.
        public var total: Int
        public var best: BestWeek

        public init(days: [GridDay], total: Int, best: BestWeek) {
            self.days = days
            self.total = total
            self.best = best
        }
    }

    /// This week so far, today included, and the best week since when.
    /// Earlier weeks count in full; weeks with no record count as 0. Weeks
    /// start on `firstWeekday`: pass the locale's, from `Calendar.firstWeekday`
    /// through `Weekday(calendarWeekday:)`, so the week matches History's.
    public static func weekSoFar(days: [DayRecord], today: Today, firstWeekday: Weekday) -> WeekSoFar {
        let history = StatsHistory(days)
        func weekStart(_ number: Int) -> Int { DayKey.weekStart(ofDayNumber: number, firstWeekday: firstWeekday) }
        let thisWeek = weekStart(today.day.dayNumber)
        let week = grid(history, from: thisWeek, through: thisWeek + 6, today: today)
        let total = week.reduce(0) { $0 + ($1.count ?? 0) }

        var earlier: [Int: Int] = [:]
        for number in history.numbers where number < thisWeek {
            earlier[weekStart(number), default: 0] += history.close(number)?.counted ?? 0
        }
        return WeekSoFar(days: week, total: total, best: best(total: total, thisWeek: thisWeek, earlier: earlier))
    }

    private static func best(total: Int, thisWeek: Int, earlier: [Int: Int]) -> BestWeek {
        guard !earlier.isEmpty else { return .firstWeek }
        guard total > 0 else { return .notBest }
        guard let beaten = earlier.filter({ $0.value >= total }).keys.max() else { return .bestOnRecord }
        guard beaten < thisWeek - 7, let key = DayKey(dayNumber: beaten) else { return .notBest }
        return .bestSince(key)
    }

    // MARK: - This year

    /// This year so far, for You and the share card.
    public struct YearSoFar: Equatable, Sendable {
        public var year: Int
        /// Every commit counted this year, today's so far included.
        public var total: Int
        /// The days averaged over: from January 1, or from the first day on
        /// record if the history starts later, through today. At least 1.
        public var days: Int

        public init(year: Int, total: Int, days: Int) {
            self.year = year
            self.total = total
            self.days = days
        }

        /// The average per day.
        public var perDay: Double { Double(total) / Double(max(days, 1)) }
    }

    /// Total commits this year and the average per day, from January 1 or
    /// the first day on record, whichever is later. With no earlier record,
    /// today alone.
    public static func yearSoFar(days: [DayRecord], today: Today) -> YearSoFar {
        let history = StatsHistory(days)
        let todayNumber = today.day.dayNumber
        let januaryFirst = DayKey(year: today.day.year, month: 1, day: 1).map(\.dayNumber) ?? todayNumber
        let thisYear = history.numbers.filter { $0 >= januaryFirst && $0 < todayNumber }
        let total = thisYear.reduce(today.counted) { $0 + (history.close($1)?.counted ?? 0) }
        let firstDay = max(januaryFirst, min(history.numbers.min() ?? todayNumber, todayNumber))
        let count = todayNumber - firstDay + 1
        return YearSoFar(year: today.day.year, total: total, days: count)
    }

    // MARK: - Repos

    /// One repo's commits in a period and the period before.
    public struct RepoCount: Equatable, Sendable {
        /// "owner/name", spelled as its latest commit spells it.
        public var repo: String
        public var commits: Int
        public var previousCommits: Int
        /// This repo's part of the period's commits, 0 to 1; 0 when the
        /// period has none.
        public var share: Double

        public init(repo: String, commits: Int, previousCommits: Int, share: Double) {
            self.repo = repo
            self.commits = commits
            self.previousCommits = previousCommits
            self.share = share
        }

        /// The shift from the period before, in commits.
        public var change: Int { commits - previousCommits }
    }

    /// Which repos a period's commits went to, and how that shifted.
    public struct RepoBreakdown: Equatable, Sendable {
        /// Most commits first, then most commits the period before, then by
        /// name. Repos only in the period before come last, with 0 commits.
        public var repos: [RepoCount]
        public var total: Int
        public var previousTotal: Int

        public init(repos: [RepoCount], total: Int, previousTotal: Int) {
            self.repos = repos
            self.total = total
            self.previousTotal = previousTotal
        }
    }

    /// The repo breakdown from `from` through `through`, against the same
    /// number of days just before. Commits count by weight, in the day
    /// record they are in, and only where `counts` says so: pass the rule
    /// that decides whether a commit counted, so the totals match the day
    /// counts beside them. Repo names match case-insensitively.
    /// Empty when `from` is after `through`.
    public static func repoBreakdown(days: [DayRecord], from: DayKey, through: DayKey,
                                     counts: (CommitRecord) -> Bool) -> RepoBreakdown {
        let history = StatsHistory(days)
        let start = from.dayNumber
        let end = through.dayNumber
        guard start <= end else { return RepoBreakdown(repos: [], total: 0, previousTotal: 0) }
        let length = end - start + 1

        var names: [String: String] = [:]
        func tally(_ range: ClosedRange<Int>) -> [String: Int] {
            var totals: [String: Int] = [:]
            for number in range {
                for commit in history.record(number)?.commits ?? [] where counts(commit) {
                    let key = commit.repo.lowercased()
                    totals[key, default: 0] += commit.weight
                    names[key] = commit.repo
                }
            }
            return totals
        }
        let previous = tally((start - length)...(start - 1))
        let current = tally(start...end)
        let total = current.values.reduce(0, +)

        let repos = Set(current.keys).union(previous.keys)
            .sorted { lhs, rhs in
                (current[rhs] ?? 0, previous[rhs] ?? 0, lhs) < (current[lhs] ?? 0, previous[lhs] ?? 0, rhs)
            }
            .map { key in
                RepoCount(repo: names[key] ?? key, commits: current[key] ?? 0, previousCommits: previous[key] ?? 0,
                          share: total > 0 ? Double(current[key] ?? 0) / Double(total) : 0)
            }
        return RepoBreakdown(
            repos: repos,
            total: total,
            previousTotal: previous.values.reduce(0, +)
        )
    }
}
