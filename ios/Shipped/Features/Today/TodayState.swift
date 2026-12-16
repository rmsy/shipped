// TodayState.swift
import Foundation
import SharedKit

/// What Today works from, as the model gives it. A value the model doesn't
/// have yet (a SharedKit function still a stub, or nothing loaded) is `nil`.
struct TodayInput: Equatable {
    /// Today's day, from the day boundary.
    var day: DayKey?
    /// Today's counted commits.
    var count: Int?
    var isGoalMet: Bool?
    var goal: Int
    var days: [DayRecord]
    var countingDays: CountingDays
    /// The last day of a streak whose end the user has seen.
    var endedSeen: DayKey?
}

extension TodayInput {
    @MainActor init(model: AppModel) {
        self.init(
            day: model.todayInterval?.day,
            count: model.todayCount,
            isGoalMet: model.isGoalMet,
            goal: model.goal,
            days: model.days,
            countingDays: model.settings.countingDays.value,
            endedSeen: model.syncedMarkers.streakEndedSeen.value
        )
    }
}

/// What Today shows. Pure, so each state is tested without a screen.
struct TodayState: Equatable {
    enum Phase: Equatable {
        /// A counting day: the count fills toward the goal.
        case counting
        /// Today doesn't count. `back` is the next day that does.
        case dayOff(back: DayKey?)
    }

    /// Today, if the day boundary could say.
    var day: DayKey?
    var phase: Phase
    /// Counted commits today; it keeps counting past the goal ("7 of 5").
    var count: Int
    var goal: Int
    var isGoalMet: Bool
    /// The running streak in days; 0 when there is none.
    var streak: Int
    /// A streak that ended and whose end the user hasn't seen yet.
    var ended: StreakEnd?

    init(_ input: TodayInput) {
        day = input.day
        count = input.count ?? 0
        goal = input.goal
        isGoalMet = input.isGoalMet ?? false
        guard let today = input.day else {
            // Without today's day nothing else can be worked out: show the
            // count as it stands.
            phase = .counting
            streak = 0
            ended = nil
            return
        }

        phase = input.countingDays.days.contains(today.weekday)
            ? .counting
            : .dayOff(back: Self.nextCountingDay(after: today, countingDays: input.countingDays))

        let summary = Streaks.summary(days: input.days, today: today, todayMet: isGoalMet,
                                      countingDays: input.countingDays, endedSeen: input.endedSeen)
        streak = summary.current?.length ?? 0
        ended = summary.ended.map { streak in
            StreakEnd(
                lastDay: streak.last,
                length: streak.length,
                best: summary.longest?.length ?? streak.length,
                missed: Self.missed(after: streak.last, today: today, countingDays: input.countingDays)
            )
        }
    }

    /// The fill's level: the share of the height below its top edge. Until
    /// the goal is met it stays below the met height, even if the count has
    /// reached the goal first.
    var fillLevel: Double {
        let fraction = GoalFill.fraction(count: count, goal: goal)
        return isGoalMet ? fraction : min(fraction, Self.highestUnmetLevel)
    }

    /// The board's highest level before the goal is met.
    static let highestUnmetLevel = 0.78

    /// Where the count and lines rest once the goal is met: 40% up, as on
    /// the board.
    static let metTextLevel = 0.4

    /// Whether shipping today still adds to a streak: a counting day whose
    /// goal isn't met yet.
    var canStartStreakToday: Bool { phase == .counting && !isGoalMet }

    /// The first day after `day` that counts. Every week has one, so it is
    /// `nil` only past the year 9999.
    static func nextCountingDay(after day: DayKey, countingDays: CountingDays) -> DayKey? {
        (1...7).lazy
            .compactMap { day.adding(days: $0) }
            .first { countingDays.days.contains($0.weekday) }
    }

    /// When the counting day that ended a streak was, as the headline says it.
    private static func missed(after last: DayKey, today: DayKey, countingDays: CountingDays) -> StreakEnd.Missed {
        guard let day = nextCountingDay(after: last, countingDays: countingDays) else { return .earlier }
        if day == today.adding(days: -1) { return .yesterday }
        // Within the last week a weekday names it without doubt.
        if let weekAgo = today.adding(days: -7), day > weekAgo, day < today { return .on(day) }
        return .earlier
    }
}

/// A streak that ended, for "Streak ended".
struct StreakEnd: Equatable, Identifiable {
    /// When the day that ended it was.
    enum Missed: Equatable {
        case yesterday
        /// Within the last week.
        case on(DayKey)
        case earlier
    }

    /// The streak's last met day: what "Got it" marks as seen.
    var lastDay: DayKey
    var length: Int
    /// The longest streak so far, this one included.
    var best: Int
    var missed: Missed

    var id: DayKey { lastDay }
    var wasTheBest: Bool { length >= best }
}
