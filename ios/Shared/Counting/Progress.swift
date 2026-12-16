// Progress.swift
import Foundation

/// A day's progress: the sum of the weights of its commits after the
/// accounts, filters, branch rules and co-authored setting are applied, and
/// whether the goal is met. Pure. (Named so as not to shadow Foundation's
/// `Progress`.)
///
/// A stub until #95.
public enum DayProgress {
    public static let ticket = 95

    public static func counted(_ record: DayRecord, settings: UserSettings) throws -> Int {
        throw NotImplemented("DayProgress.counted", ticket: ticket)
    }

    public static func isGoalMet(_ record: DayRecord, settings: UserSettings) throws -> Bool {
        throw NotImplemented("DayProgress.isGoalMet", ticket: ticket)
    }
}
