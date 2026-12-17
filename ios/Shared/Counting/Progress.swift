// Progress.swift
import Foundation

/// A commit that counts on a day, with the weight it counts for and the
/// arrival that put it on that day.
public struct CountedCommit: Equatable, Sendable {
    public var commit: CommitRecord
    /// Its weight under "Default branch only" (a squash carries its pull
    /// request's count); 1 under "Any branch".
    public var weight: Int
    /// When it landed on the default branch, or under "Any branch" when it
    /// was first pushed.
    public var countedAt: Date

    public init(commit: CommitRecord, weight: Int, countedAt: Date) {
        self.commit = commit
        self.weight = weight
        self.countedAt = countedAt
    }
}

/// A day's progress: the sum of the weights of its commits after the
/// accounts, co-authored setting, filters and branch rules are applied, and whether the goal is
/// met. Every screen and decision that shows or acts on progress asks here.
/// Pure: the settings and time zone are passed in, and the settings in
/// effect now apply to the whole of today. (Named so as not to shadow
/// Foundation's `Progress`.)
///
/// A day that has ended keeps the progress and goal it ended with: only
/// `countedCommits` works it out again by the settings passed in.
public enum DayProgress {
    /// The day's commits that count, each once, in commit ID order, by the
    /// settings passed in, even for a day that has ended.
    ///
    /// A commit counts when it arrived on this day by its repo's branch
    /// rule, one of its accounts was linked and not yet removed when it
    /// arrived (with co-authored commits off, one that authored it), and its
    /// repo is included. "Default branch only" counts it on
    /// the day it landed on the default branch, with its weight; "Any
    /// branch" on the day it was first pushed, with weight 1.
    public static func countedCommits(_ record: DayRecord, settings: UserSettings,
                                      timeZone: TimeZone) throws -> [CountedCommit] {
        let interval = try DayBoundary.interval(of: record.day, dayEnd: settings.dayEnd.value, timeZone: timeZone)
        var byID: [CommitID: CountedCommit] = [:]
        for commit in record.commits {
            guard let counted = counting(commit, in: interval, settings: settings) else { continue }
            if let other = byID[commit.id], other.weight >= counted.weight { continue }
            byID[commit.id] = counted
        }
        return byID.values.sorted { $0.commit.id < $1.commit.id }
    }

    /// The day's progress. For a day that has ended, the progress it ended
    /// with.
    public static func counted(_ record: DayRecord, settings: UserSettings, timeZone: TimeZone) throws -> Int {
        if let close = record.close { return close.counted }
        return total(try countedCommits(record, settings: settings, timeZone: timeZone))
    }

    /// Whether the day's progress reaches the goal in `settings`, the goal in
    /// effect now: raising it above the progress makes it not met, and
    /// lowering it can make it met. For a day that has ended, whether it was
    /// met then.
    public static func isGoalMet(_ record: DayRecord, settings: UserSettings, timeZone: TimeZone) throws -> Bool {
        if let close = record.close { return close.met }
        return try counted(record, settings: settings, timeZone: timeZone) >= settings.goal.value
    }

    /// When the day's progress first reached the goal in `settings`, by the
    /// time each counted commit arrived; `nil` if it hasn't. For a day that
    /// has ended, when it was met then.
    public static func goalMetAt(_ record: DayRecord, settings: UserSettings, timeZone: TimeZone) throws -> Date? {
        if record.close != nil { return record.goalMetAt }
        return metAt(try countedCommits(record, settings: settings, timeZone: timeZone), goal: settings.goal.value)
    }

    /// Whether `day` is a counting day, by the "which days count" setting;
    /// otherwise it is a day off.
    public static func isCountingDay(_ day: DayKey, settings: UserSettings) -> Bool {
        settings.countingDays.value.days.contains(day.weekday)
    }

    /// What kind of day `day` is: a day off when its weekday doesn't count,
    /// even if the subscription had lapsed too; lapsed when the subscription
    /// had lapsed; otherwise counting. Closing a day and today's kind both
    /// ask here.
    public static func kind(of day: DayKey, settings: UserSettings, subscriptionLapsed: Bool) -> DayKind {
        if !isCountingDay(day, settings: settings) { return .dayOff }
        return subscriptionLapsed ? .lapsed : .counting
    }

    /// The day as it ended: the goal in effect at `closedAt`, the progress,
    /// what kind of day it was (`kind(of:settings:subscriptionLapsed:)`), and
    /// when the goal was met (`nil` unless it was met on a counting day). A
    /// day that already ended is returned unchanged, so later changes to the
    /// goal, filters or rules never rewrite it.
    public static func closeDay(_ record: DayRecord, settings: UserSettings, timeZone: TimeZone,
                                closedAt: Date, subscriptionLapsed: Bool) throws -> DayRecord {
        guard record.close == nil else { return record }
        let commits = try countedCommits(record, settings: settings, timeZone: timeZone)
        let close = DayClose(goal: settings.goal.value, counted: total(commits),
                             kind: kind(of: record.day, settings: settings, subscriptionLapsed: subscriptionLapsed),
                             closedAt: closedAt)
        var result = record
        result.close = close
        result.goalMetAt = close.met ? metAt(commits, goal: close.goal) : nil
        return result
    }

    private static func total(_ commits: [CountedCommit]) -> Int {
        commits.reduce(0) { $0 + $1.weight }
    }

    /// When `commits`, taken in the order they arrived, first reach `goal`.
    private static func metAt(_ commits: [CountedCommit], goal: Int) -> Date? {
        var total = 0
        for commit in commits.sorted(by: { ($0.countedAt, $0.commit.id) < ($1.countedAt, $1.commit.id) }) {
            total += commit.weight
            if total >= goal { return commit.countedAt }
        }
        return nil
    }

    /// `commit` as it counts on the day `interval`, or `nil` if it doesn't.
    private static func counting(_ commit: CommitRecord, in interval: DayInterval,
                                 settings: UserSettings) -> CountedCommit? {
        let arrival: Date?
        let weight: Int
        switch Filters.branchRule(for: commit.repo, settings: settings) {
        case .defaultBranchOnly:
            arrival = commit.landedAt
            weight = commit.weight
        case .anyBranch:
            arrival = commit.receivedAt
            weight = 1
        }
        guard let arrival, interval.contains(arrival),
              Filters.isLinked(Filters.accounts(of: commit, settings: settings), at: arrival, settings: settings),
              Filters.includes(repo: commit.repo, settings: settings) else {
            return nil
        }
        return CountedCommit(commit: commit, weight: weight, countedAt: arrival)
    }
}
