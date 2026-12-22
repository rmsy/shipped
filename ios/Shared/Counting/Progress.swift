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
/// `countedCommits` works it out again by the settings passed in. Two
/// things change a close after the fact: a change of the day end or the
/// time zone, which moves commits across the bounds of the day before today
/// (`movingBounds`), and commits the Worker received inside the day that
/// reached the phone after it closed (`countingLate`).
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
    /// goal, filters or rules never rewrite it (only a moved day end does,
    /// through `movingBounds`, and commits received in time that arrived
    /// late, through `countingLate`).
    public static func closeDay(_ record: DayRecord, settings: UserSettings, timeZone: TimeZone,
                                closedAt: Date, subscriptionLapsed: Bool) throws -> DayRecord {
        guard record.close == nil else { return record }
        let commits = try countedCommits(record, settings: settings, timeZone: timeZone)
        let close = DayClose(goal: settings.goal.value, counted: total(commits),
                             kind: kind(of: record.day, settings: settings, subscriptionLapsed: subscriptionLapsed),
                             closedAt: closedAt, countedBy: DayEndBasis(settings, timeZone: timeZone))
        var result = record
        result.close = close
        result.goalMetAt = close.met ? metAt(commits, goal: close.goal) : nil
        return result
    }

    /// A closed day worked out again after its bounds moved from `closed`
    /// to `new`, because the day end or the time zone changed: the one time
    /// a close changes after the fact. Only the commits whose arrival now
    /// falls on the other side of a bound change it: those that left the
    /// day are taken off its progress, those that came in are added, each
    /// with the weight it counts for by `settings`. Every other commit
    /// counts as it did when the day closed, and its goal, kind and close
    /// time stay as they were. Whether it was met follows, and so does the
    /// "met" time: kept when no commit that moved came before it, otherwise
    /// when the day's commits, in the order they arrived, first reached the
    /// goal. A day that isn't closed, or that no commit crossed, is returned
    /// unchanged.
    ///
    /// - Parameters:
    ///   - closed: The day as it was when it closed, by the old day end and
    ///     zone.
    ///   - new: The day as it is now. A caller that leaves the day before as
    ///     it ended passes `closed.start` as its start.
    public static func movingBounds(of record: DayRecord, closed: DayInterval, to new: DayInterval,
                                    settings: UserSettings) -> DayRecord {
        guard let before = record.close, new != closed else { return record }
        let either = DayInterval(day: record.day, start: min(closed.start, new.start),
                                 end: max(closed.end, new.end))
        var came: [CountedCommit] = []
        var left: [CountedCommit] = []
        for commit in record.commits {
            guard let counted = counting(commit, in: either, settings: settings) else { continue }
            switch (closed.contains(counted.countedAt), new.contains(counted.countedAt)) {
            case (false, true): came.append(counted)
            case (true, false): left.append(counted)
            default: break
            }
        }
        guard !came.isEmpty || !left.isEmpty else { return record }
        var close = before
        close.counted = max(before.counted - total(left) + total(came), 0)
        var result = record
        result.close = close
        guard close.met else {
            result.goalMetAt = nil
            return result
        }
        // A "met" time no moved commit came before stands.
        if before.met, let metAt = record.goalMetAt, new.contains(metAt),
           !(came + left).contains(where: { $0.countedAt <= metAt }) {
            return result
        }
        let counted = record.commits.compactMap { counting($0, in: new, settings: settings) }
        // If the filters now count less than the close did: the time it had
        // when only commits left, or when the ones that came in reached the
        // goal on top of what it closed with.
        result.goalMetAt = metAt(counted, goal: close.goal)
            ?? (came.isEmpty ? record.goalMetAt : metAt(came, goal: close.goal - before.counted))
        return result
    }

    /// A closed day worked out again after the Worker delivered commits it
    /// received inside the day: a push that came late, or the log's answer
    /// after the phone was unreachable when the day ended (Isaac's ruling on
    /// #565). It only ever raises the count: the goal, the kind and the
    /// close time stay as they were, so a met day stays met, and a day off
    /// or a lapsed day gains the commits and still isn't a met day. A met
    /// day's "met" time is when its commits, in the order they arrived,
    /// first reached the goal. A day that isn't closed, or that gains
    /// nothing, is returned unchanged.
    ///
    /// The close doesn't say which commits it counted, so the count rises
    /// only by what it can't have counted. A delivered commit is weighed
    /// when both the Worker's own times and the day's record put it inside
    /// the day as it closed (`closedInterval`), with the weight the Worker
    /// gives it, by `settings`. Then the count gains the larger of:
    /// - what the delivery adds to what `before` held: a commit new to the
    ///   day, one that has now landed, a weight that rose;
    /// - what the delivered commits weigh beyond the close's whole count.
    ///   A commit can reach the day after it closed without passing here
    ///   (iCloud, from a device that had it in time, or the gap fill), so
    ///   it is held already when the Worker delivers it.
    ///
    /// So a commit delivered twice never counts twice, and a commit the
    /// Worker didn't deliver never raises a count. It can count too little:
    /// a commit held already, delivered without the ones the close
    /// counted, adds nothing.
    ///
    /// A commit doesn't count at all once a setting that decides it changed
    /// after the day closed (`rulesChanged`): nothing says whether it would
    /// have counted then, and later changes never rewrite a day.
    ///
    /// - Parameters:
    ///   - record: The day with the delivery filed in.
    ///   - delivered: The commits as a push or the Worker's log just
    ///     delivered them, never ones read from GitHub
    ///     (`Arrival.Contents.fromWorker`).
    ///   - before: The day as it was stored before the delivery.
    ///   - dayBefore: The close of the day before, if it has one.
    public static func countingLate(_ record: DayRecord, delivered: [CommitRecord], since before: DayRecord,
                                    dayBefore: DayClose?, settings: UserSettings,
                                    timeZone: TimeZone) throws -> DayRecord {
        guard let closed = record.close else { return record }
        let interval = try closedInterval(of: record.day, close: closed, dayBefore: dayBefore, settings: settings,
                                          timeZone: timeZone)
        func counted(_ commits: [CommitRecord]) -> [CountedCommit] {
            commits.compactMap { counting($0, in: interval, settings: settings) }
        }
        // Each delivered commit once, as the Worker has it.
        var arrived = counted(DayLedger.adding(delivered, to: DayRecord(day: record.day)).commits
            .filter { !rulesChanged(for: $0, after: closed.closedAt, settings) })
        guard !arrived.isEmpty else { return record }
        let all = counted(record.commits)
        let inside = Set(all.map(\.commit.id))
        arrived.removeAll { !inside.contains($0.commit.id) }

        let ids = Set(arrived.map(\.commit.id))
        let held = Dictionary(counted(before.commits.filter { ids.contains($0.id) }).map { ($0.commit.id, $0.weight) },
                              uniquingKeysWith: max)
        let late = arrived.reduce(0) { $0 + max($1.weight - (held[$1.commit.id] ?? 0), 0) }
        let gained = max(late, total(arrived) - closed.counted)
        guard gained > 0 else { return record }

        var close = closed
        close.counted += gained
        var result = record
        result.close = close
        guard close.met else { return result }
        // If the filters now count less than the close did, the day's
        // commits don't reach the goal by themselves: then it was met by
        // the last of the delivered ones.
        let met = metAt(all, goal: close.goal) ?? arrived.map(\.countedAt).max()
        // A day that was met already can only have been met sooner.
        result.goalMetAt = [closed.met ? record.goalMetAt : nil, met].compactMap { $0 }.min()
        return result
    }

    /// Whether a setting that decides if `commit` counts changed after
    /// `time`: the branch rule or its repo's own, the co-authored setting,
    /// or its owner's or repo's switch. A setting added to `counting`
    /// belongs here too. Not the accounts: the Worker holds a commit only
    /// for an account that was linked when it was pushed.
    private static func rulesChanged(for commit: CommitRecord, after time: Date, _ settings: UserSettings) -> Bool {
        let repo = commit.repo.lowercased()
        let owner = String(repo.prefix { $0 != "/" })
        let changes = [settings.branchRule.changedAt, settings.coAuthored.changedAt,
                       settings.repoBranchRules[repo]?.changedAt, settings.ownerSwitches[owner]?.changedAt,
                       settings.repoSwitches[repo]?.changedAt]
        return changes.contains { $0.map { $0 > time } ?? false }
    }

    /// The bounds a closed day was counted by. It ends by its close's day
    /// end and zone (`DayClose.countedBy`), or by the ones passed in for a
    /// close from before that was recorded. It starts where the day before
    /// ended by that day's own close: a day whose end moved keeps the
    /// start it closed with (`DayRefiler`), and a commit never counts on
    /// two closed days.
    private static func closedInterval(of day: DayKey, close: DayClose, dayBefore: DayClose?,
                                       settings: UserSettings, timeZone: TimeZone) throws -> DayInterval {
        func interval(of day: DayKey, by basis: DayEndBasis?) throws -> DayInterval {
            if let basis, let zone = TimeZone(identifier: basis.timeZone) {
                return try DayBoundary.interval(of: day, dayEnd: basis.dayEnd, timeZone: zone)
            }
            return try DayBoundary.interval(of: day, dayEnd: settings.dayEnd.value, timeZone: timeZone)
        }
        var result = try interval(of: day, by: close.countedBy)
        if let basis = dayBefore?.countedBy, let yesterday = day.adding(days: -1) {
            result.start = try interval(of: yesterday, by: basis).end
        }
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
