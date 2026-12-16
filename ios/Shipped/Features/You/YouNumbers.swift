// YouNumbers.swift
import Foundation
import SharedKit

/// The four numbers on You, worked out from the day records with SharedKit's
/// streak and stats functions, so the screen does no arithmetic of its own.
/// A number that can't be worked out yet is `nil`, and You leaves it out
/// rather than show a 0 that isn't true.
struct YouNumbers: Equatable {
    /// The streak still running; 0 when there is none.
    var currentStreak: Int
    /// The longest streak so far; `nil` before the first met day.
    var longestStreak: Int?
    /// Every commit counted this year, today's so far included; `nil` while
    /// today's count is unknown.
    var commitsThisYear: Int?
    /// The average per day this year; `nil` until a whole day is on record,
    /// since an average of today alone is only today's count so far.
    var averagePerDay: Double?

    /// Share is offered only for a streak there is something to show of.
    var canShareStreak: Bool { currentStreak > 0 }

    /// - Parameters:
    ///   - days: The day records, any order.
    ///   - today: The day still open.
    ///   - todayCount: Today's count so far, or `nil` if it couldn't be
    ///     worked out.
    ///   - todayMet: Whether today's goal is met now.
    ///   - goal: The goal in effect now.
    ///   - countingDays: Which days count now.
    init(days: [DayRecord], today: DayKey, todayCount: Int?, todayMet: Bool, goal: Int,
         countingDays: CountingDays) {
        let streaks = Streaks.summary(days: days, today: today, todayMet: todayMet, countingDays: countingDays)
        currentStreak = streaks.current?.length ?? 0
        longestStreak = streaks.longest?.length

        guard let todayCount else { return }
        let year = Stats.yearSoFar(days: days, today: Stats.Today(day: today, counted: todayCount, goal: goal))
        commitsThisYear = year.total
        averagePerDay = year.days > 1 ? year.perDay : nil
    }
}

extension YouNumbers {
    /// The numbers for what the model holds now; `nil` while it can't say
    /// which day it is.
    @MainActor init?(_ model: AppModel) {
        guard let today = model.todayInterval?.day else { return nil }
        self.init(
            days: model.days,
            today: today,
            todayCount: model.todayCount,
            todayMet: Self.todayMet(isGoalMet: model.isGoalMet, subscription: model.subscription),
            goal: model.goal,
            countingDays: model.settings.countingDays.value
        )
    }

    /// Whether today adds to the streak: its goal is met and the
    /// subscription hasn't ended, since lapsed days neither add to nor end
    /// a streak. A payment problem keeps Shipped working, so it still adds.
    static func todayMet(isGoalMet: Bool?, subscription: SubscriptionState?) -> Bool {
        isGoalMet == true && subscription?.status != .expired
    }
}
