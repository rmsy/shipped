// SyncLedger.swift
import Foundation

/// What this device knows iCloud holds: each record's fingerprint as it was
/// last sent or fetched. A record whose value here differs has a change to
/// send, so changes made with iCloud off, signed out or full go up as soon
/// as sync runs again, and nothing is sent twice. Kept by the app, on this
/// device only.
public struct SyncLedger: Codable, Equatable, Sendable {
    /// Fingerprints by record name.
    public private(set) var synced: [String: String] = [:]

    public init() {}

    /// The records whose value here isn't what iCloud was last known to hold.
    public func needsSending(_ records: [SyncRecord]) -> [SyncRecordName] {
        records.filter { synced[$0.name.rawValue] != $0.fingerprint }.map(\.name)
    }

    /// iCloud holds `record` now: it was sent, or fetched and merged with
    /// nothing more to send.
    public mutating func noteSynced(_ record: SyncRecord) {
        synced[record.name.rawValue] = record.fingerprint
    }

    /// iCloud's copy is gone or unknown: the record is sent again.
    public mutating func forget(_ name: SyncRecordName) {
        synced[name.rawValue] = nil
    }

    /// Nothing is known about iCloud: every record is sent again, and merged
    /// with whatever iCloud holds.
    public mutating func reset() {
        synced = [:]
    }
}
