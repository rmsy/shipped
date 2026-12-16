// Merge.swift
import Foundation

/// How two devices' versions merge. Pure: a day is a union of commit IDs
/// that never lowers a count; each setting takes its most recent change.
///
/// A stub until #105.
public enum Merge {
    public static let ticket = 105

    public static func days(_ local: DayRecord, _ remote: DayRecord) throws -> DayRecord {
        throw NotImplemented("Merge.days", ticket: ticket)
    }

    public static func settings(_ local: UserSettings, _ remote: UserSettings) throws -> UserSettings {
        throw NotImplemented("Merge.settings", ticket: ticket)
    }
}
