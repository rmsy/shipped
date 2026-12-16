// Stats.swift
import Foundation

/// The 28-day baseline, trends, usual finish time and repos, computed from
/// daily records. Pure.
///
/// A stub until #97.
public enum Stats {
    public static let ticket = 97

    /// Average commits per counting day over the 28 days before `today`.
    public static func baseline(days: [DayRecord], today: DayKey) throws -> Double {
        throw NotImplemented("Stats.baseline", ticket: ticket)
    }
}
