// GoalHistory.swift
import Observation
import SwiftUI
import SharedKit

/// The user's last 28 days on GitHub (#103), for the goal step to show
/// behind its number. Kept in memory while onboarding runs, so coming back
/// to the step shows them at once; never saved.
@MainActor
@Observable
final class GoalHistory {
    /// Commits a day over the 28 days before today, oldest first; nil when
    /// GitHub can't say in time.
    typealias Source = @MainActor () async -> [Int]?

    /// Commits a day; nil until they are read, and when there is nothing to
    /// show: GitHub couldn't say, or there were no commits.
    private(set) var days: [Int]?
    /// Whether an answer is still to come.
    var isReading: Bool { reading != nil }

    @ObservationIgnored private let source: Source
    private var reading: Task<Void, Never>?
    /// Whether GitHub answered, with no commits too.
    @ObservationIgnored private var hasAnswer = false

    init(source: @escaping Source) {
        self.source = source
    }

    /// Reads the days unless GitHub answered already or is about to. `again`
    /// reads them afresh, as when an account was just connected.
    func read(again: Bool = false) {
        if again {
            reading?.cancel()
            reading = nil
            days = nil
            hasAnswer = false
        }
        guard !hasAnswer, reading == nil else { return }
        reading = Task {
            let found = await source()
            guard !Task.isCancelled else { return }
            days = found.flatMap { days in days.contains { $0 > 0 } ? days : nil }
            hasAnswer = found != nil
            reading = nil
        }
    }
}

extension GoalHistory {
    /// The app's, read from GitHub.
    static let live = GoalHistory { await Backfill.baseline()?.days.map(\.commits) }

    #if DEBUG
    /// A fixture's: the prototype's 28 days.
    static let sample = GoalHistory { sampleDays }
    static let sampleDays = [4, 7, 6, 2, 9, 0, 1, 5, 3, 8, 6, 11, 0, 3, 7, 4, 6, 5, 10, 2, 0, 6, 9, 3, 5, 7, 1, 3]
    #endif
}

extension AppModel {
    /// The last 28 days the goal step shows: a sample on fixture data.
    var goalHistory: GoalHistory {
        #if DEBUG
        if runsOnFixture { return .sample }
        #endif
        return .live
    }
}

extension EnvironmentValues {
    /// Stands in for the model's, for a scene with no history. `nil` uses
    /// the model's.
    @Entry var goalHistory: GoalHistory? = nil
}
