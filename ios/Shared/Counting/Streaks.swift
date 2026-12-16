// Streaks.swift
import Foundation

/// Streaks, computed from daily records and never stored. Pure.
///
/// A stub until #96.
public enum Streaks {
    public static let ticket = 96

    /// The current streak as of `today`.
    public static func current(days: [DayRecord], today: DayKey) throws -> Int {
        throw NotImplemented("Streaks.current", ticket: ticket)
    }
}
