// DayLedger.swift
import Foundation

/// Adds commit records to a day: a union by commit ID that keeps the higher
/// weight and the earliest of each time, and never removes one. Pure.
///
/// A stub until #95.
public enum DayLedger {
    public static let ticket = 95

    public static func adding(_ commits: [CommitRecord], to record: DayRecord) throws -> DayRecord {
        throw NotImplemented("DayLedger.adding", ticket: ticket)
    }
}
