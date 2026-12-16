// YouNumbers.swift
import Foundation
import SharedKit

/// The four numbers on You, from the streaks and the year that `AppModel`
/// works out once per load, so You agrees with Today and does no arithmetic
/// of its own. A number that can't be worked out yet is `nil`, and You
/// leaves it out rather than show a 0 that isn't true.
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
    ///   - streaks: The model's streaks.
    ///   - year: The model's year so far, or `nil` while today's count is
    ///     unknown.
    init(streaks: StreakSummary, year: Stats.YearSoFar?) {
        currentStreak = streaks.current?.length ?? 0
        longestStreak = streaks.longest?.length
        commitsThisYear = year?.total
        averagePerDay = year.flatMap { $0.days > 1 ? $0.perDay : nil }
    }
}

extension YouNumbers {
    /// The numbers for what the model holds now; `nil` while it can't say
    /// which day it is.
    @MainActor init?(_ model: AppModel) {
        guard let streaks = model.streaks else { return nil }
        self.init(streaks: streaks, year: model.year)
    }
}
