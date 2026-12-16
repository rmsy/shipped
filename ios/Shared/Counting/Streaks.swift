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

/// A streak that a missed counting day ended.
public struct EndedStreak: Equatable, Sendable {
    public var streak: Streak
    /// The counting day that ended it: the first day after it judged
    /// missed, by its own close if it has one.
    public var endedBy: DayKey

    public init(streak: Streak, endedBy: DayKey) {
        self.streak = streak
        self.endedBy = endedBy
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
    public var ended: EndedStreak?

    public init(current: Streak? = nil, longest: Streak? = nil, ended: EndedStreak? = nil) {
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
        func counts(_ number: Int) -> Bool { countingDays.days.contains(Weekday(dayNumber: number)) }
        // The first of the days `from..<to` that counts, if any. Any seven
        // days in a row hold one, since at least one weekday counts.
        func firstCounting(from: Int, to: Int) -> Int? {
            (from..<min(to, from + 7)).first(where: counts)
        }

        let todayNumber = today.dayNumber
        // Walk the records, not the calendar, so one stray old record costs
        // nothing. Merging leaves one record a day; if not, a closed one
        // sorts first and the rest are skipped.
        let ordered = days.indices
            .map { (number: days[$0].day.dayNumber, openFirst: days[$0].close == nil ? 1 : 0, index: $0) }
            .filter { $0.number < todayNumber }
            .sorted { ($0.number, $0.openFirst) < ($1.number, $1.openFirst) }

        var run: Streak?
        var longest: Streak?
        // The streak the last miss ended, and that miss's day number.
        var broken: (streak: Streak, by: Int)?

        func meet(_ day: DayKey) {
            let streak = Streak(first: run?.first ?? day, last: day, length: (run?.length ?? 0) + 1)
            run = streak
            if streak.length >= longest?.length ?? 0 { longest = streak }
        }
        // Only the first miss after a run ends it; later ones keep its day.
        func miss(_ number: Int) {
            if let run { broken = (run, number) }
            run = nil
        }

        var previous: Int?
        for (number, _, index) in ordered where number != previous {
            // A counting day with no record between two records is missed.
            if let previous, let gap = firstCounting(from: previous + 1, to: number) { miss(gap) }
            previous = number
            let record = days[index]
            switch judge(record, counts: counts(number)) {
            case .met:
                meet(record.day)
                broken = nil
            case .missed:
                miss(number)
            case .skipped:
                break
            }
        }
        if let previous, let gap = firstCounting(from: previous + 1, to: todayNumber) { miss(gap) }

        if todayMet, counts(todayNumber) { meet(today) }

        let ended = broken.flatMap { broken in
            broken.streak.last == endedSeen ? nil : DayKey(dayNumber: broken.by).map {
                EndedStreak(streak: broken.streak, endedBy: $0)
            }
        }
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
