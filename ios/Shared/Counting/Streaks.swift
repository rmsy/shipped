// Streaks.swift
import Foundation

/// A run of consecutive counting days on which the goal was met. Days off
/// and lapsed days inside it are skipped: they neither add to nor end it.
public struct Streak: Equatable, Sendable {
    /// The first met day.
    public var first: DayKey
    /// The last met day.
    public var last: DayKey
    /// How many days were met, not counting the days skipped inside it.
    public var length: Int

    public init(first: DayKey, last: DayKey, length: Int) {
        self.first = first
        self.last = last
        self.length = length
    }
}

/// Everything the screens show about streaks, from one pass over the days.
public struct StreakSummary: Equatable, Sendable {
    /// The streak still running, if any: it counts today once today's goal
    /// is met, and today does not end it while the day is open.
    public var current: Streak?
    /// The longest streak so far. On a tie, the most recent one, so a
    /// current streak that matches the best is the best.
    public var longest: Streak?
    /// The streak that the last missed counting day ended, until a closed
    /// counting day is met again or its end is seen, so "Streak ended" shows
    /// on the first open after the miss even if days passed in between.
    /// Meeting today's goal doesn't clear it: the user still hasn't seen it.
    public var ended: Streak?

    public init(current: Streak? = nil, longest: Streak? = nil, ended: Streak? = nil) {
        self.current = current
        self.longest = longest
        self.ended = ended
    }
}

/// Streaks, computed from daily records every time and never stored, so two
/// devices cannot disagree about one. Pure.
///
/// Each closed day is judged by its own close: the goal in effect that day
/// and whether it was a counting day, a day off or a lapsed day. A day on
/// which the emergency pass was used is judged like any other. Days before
/// the first record do not exist. A day after it with no record, or one
/// that never closed, is judged by the counting days passed in: on a day
/// that counts it is missed, unless an unclosed record shows the goal was
/// met.
public enum Streaks {
    /// The streak lengths that are milestones, in order. Placeholder values:
    /// Isaac has not picked them.
    public static let milestones = [7, 30, 100, 365]

    /// Works out the current, longest and just-ended streaks.
    ///
    /// - Parameters:
    ///   - days: The day records, one per day, in any order.
    ///   - today: The day that is still open. Records after it are ignored,
    ///     and its own record's close, if any, is not read.
    ///   - todayMet: Whether today's goal is met now. Pass `false` while
    ///     the subscription has lapsed. Today adds to the streak only if it
    ///     is also one of `countingDays`.
    ///   - countingDays: Which days count now, for today and for days that
    ///     have no close.
    ///   - endedSeen: The last day of a streak whose end the user has seen
    ///     (`SyncedMarkers.streakEndedSeen`), so "Streak ended" shows once.
    public static func summary(days: [DayRecord], today: DayKey, todayMet: Bool,
                               countingDays: CountingDays, endedSeen: DayKey? = nil) -> StreakSummary {
        func counts(_ number: Int) -> Bool { countingDays.days.contains(StatsCalendar.weekday(number)) }
        // Whether any of the days `from..<to` counts. Seven or more always
        // hold one, since at least one weekday counts.
        func anyCounts(from: Int, to: Int) -> Bool {
            to - from >= 7 || (from..<to).contains(where: counts)
        }

        let todayNumber = StatsCalendar.number(today)
        // Walk the records, not the calendar, so one stray old record costs
        // nothing. Merging leaves one record a day; if not, a closed one
        // sorts first and the rest are skipped.
        let ordered = days.indices
            .map { (number: StatsCalendar.number(days[$0].day), openFirst: days[$0].close == nil ? 1 : 0, index: $0) }
            .filter { $0.number < todayNumber }
            .sorted { ($0.number, $0.openFirst) < ($1.number, $1.openFirst) }

        var run: Streak?
        var longest: Streak?
        var broken: Streak?

        func meet(_ day: DayKey) {
            let streak = Streak(first: run?.first ?? day, last: day, length: (run?.length ?? 0) + 1)
            run = streak
            if streak.length >= longest?.length ?? 0 { longest = streak }
        }
        func miss() {
            broken = run ?? broken
            run = nil
        }

        var previous: Int?
        for (number, _, index) in ordered where number != previous {
            // A counting day with no record between two records is missed.
            if let previous, anyCounts(from: previous + 1, to: number) { miss() }
            previous = number
            let record = days[index]
            switch judge(record, counts: counts(number)) {
            case .met:
                meet(record.day)
                broken = nil
            case .missed:
                miss()
            case .skipped:
                break
            }
        }
        if let previous, anyCounts(from: previous + 1, to: todayNumber) { miss() }

        if todayMet, counts(todayNumber) { meet(today) }

        let ended = broken.flatMap { $0.last == endedSeen ? nil : $0 }
        return StreakSummary(current: run, longest: longest, ended: ended)
    }

    /// The milestones a streak of `length` days has reached, in order.
    public static func reachedMilestones(_ length: Int) -> [Int] {
        milestones.filter { $0 <= length }
    }

    /// The next milestone after a streak of `length` days, or `nil` past the
    /// last one.
    public static func nextMilestone(after length: Int) -> Int? {
        milestones.first { $0 > length }
    }

    // MARK: Judging a day

    private enum Judgement { case met, missed, skipped }

    private static func judge(_ record: DayRecord, counts: Bool) -> Judgement {
        if let close = record.close {
            guard close.kind == .counting else { return .skipped }
            return close.met ? .met : .missed
        }
        guard counts else { return .skipped }
        return record.goalMetAt != nil ? .met : .missed
    }
}
