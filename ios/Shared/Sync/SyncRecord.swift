// SyncRecord.swift
import Foundation

/// The name of one synced record: which kind it is, and which day, setting,
/// account, week or dismissal it holds. One record per day, per setting or
/// small group of settings, per linked account, per pass use and per
/// dismissal, so two devices changing different things never touch the same
/// record. The raw value is the CloudKit record name.
public struct SyncRecordName: Hashable, Comparable, Sendable, CustomStringConvertible {
    public enum Kind: String, CaseIterable, Sendable {
        case day = "Day"
        case setting = "Setting"
        case account = "Account"
        case passUse = "PassUse"
        case dismissal = "Dismissal"
        case marker = "Marker"
        case repoCatalog = "RepoCatalog"

        /// The CloudKit record type.
        public var recordType: String { rawValue }

        /// The record name's prefix.
        var prefix: String {
            switch self {
            case .day: "day"
            case .setting: "setting"
            case .account: "account"
            case .passUse: "pass"
            case .dismissal: "dismissal"
            case .marker: "marker"
            case .repoCatalog: "repos"
            }
        }
    }

    public let kind: Kind
    /// The record name: "day.2026-12-15", "setting.goal",
    /// "dismissal.message.<id>". CloudKit takes ASCII up to 255 characters,
    /// so the key after the prefix is percent-encoded, and a long one
    /// shortened with a hash (its payload still says which key it is).
    public let rawValue: String

    init(_ kind: Kind, _ key: String) {
        self.kind = kind
        rawValue = "\(kind.prefix).\(Self.encoded(key))"
    }

    /// The name for a record name, or `nil` for a kind this version doesn't
    /// know (a newer version's), which is then left alone.
    public init?(rawValue: String) {
        guard let dot = rawValue.firstIndex(of: "."),
              let kind = Kind.allCases.first(where: { $0.prefix == rawValue[..<dot] }) else { return nil }
        self.kind = kind
        self.rawValue = rawValue
    }

    /// What the record holds, within its kind: a day, a setting's name, an
    /// account's ID, a pass week, "<kind>.<id>" for a dismissal (an email's
    /// hash for an email). `nil` when the name was shortened.
    public var key: String? {
        guard let dot = rawValue.firstIndex(of: ".") else { return nil }
        let encodedKey = String(rawValue[rawValue.index(after: dot)...])
        guard let key = encodedKey.removingPercentEncoding, Self.encoded(key) == encodedKey else { return nil }
        return key
    }

    public var description: String { rawValue }

    public static func < (lhs: SyncRecordName, rhs: SyncRecordName) -> Bool { lhs.rawValue < rhs.rawValue }

    // MARK: Names

    public static func day(_ day: DayKey) -> SyncRecordName { SyncRecordName(.day, day.rawValue) }
    public static func setting(_ setting: SyncedSetting) -> SyncRecordName {
        SyncRecordName(.setting, setting.rawValue)
    }
    public static func account(_ id: GitHubUserID) -> SyncRecordName { SyncRecordName(.account, String(id)) }
    public static func passUse(week: DayKey) -> SyncRecordName { SyncRecordName(.passUse, week.rawValue) }
    /// An email is named by its hash: record names, unlike payloads, aren't
    /// end-to-end encrypted.
    public static func dismissal(_ dismissal: Dismissal.Kind, _ id: String) -> SyncRecordName {
        switch dismissal {
        case .message: SyncRecordName(.dismissal, "message.\(id)")
        case .email: SyncRecordName(.dismissal, "email.\(String(fnv1a(id.utf8), radix: 16).leftPadded(to: 16))")
        }
    }
    public static func marker(_ marker: SyncedMarker) -> SyncRecordName { SyncRecordName(.marker, marker.rawValue) }
    public static let repoCatalog = SyncRecordName(.repoCatalog, "list")

    // MARK: Encoding

    private static let plain = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.".utf8)
    /// Leaves room for the prefix within CloudKit's 255.
    static let longestKey = 200

    /// The key with every byte outside `plain` as %XX. A longer result keeps
    /// its start and ends with a hash of the whole key, so it still names one
    /// key (the record's payload says which).
    static func encoded(_ key: String) -> String {
        var result = ""
        for byte in key.utf8 {
            if plain.contains(byte) {
                result.unicodeScalars.append(UnicodeScalar(byte))
            } else {
                result += "%" + String(byte, radix: 16, uppercase: true).leftPadded(to: 2)
            }
        }
        guard result.count > longestKey else { return result }
        return String(result.prefix(longestKey - 17)) + "~" + String(fnv1a(key.utf8), radix: 16).leftPadded(to: 16)
    }

    /// FNV-1a, 64 bits: stable across launches and devices, unlike `hashValue`.
    static func fnv1a<Bytes: Sequence>(_ bytes: Bytes) -> UInt64 where Bytes.Element == UInt8 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

private extension String {
    func leftPadded(to width: Int) -> String {
        String(repeating: "0", count: max(0, width - count)) + self
    }
}

/// The settings that sync as records of their own. A group (the per-org or
/// per-repo entries) is one record, merged entry by entry.
public enum SyncedSetting: String, CaseIterable, Sendable {
    case goal, dayEnd, countingDays, branchRule, coAuthored, notifications, uncountedCardOff
    case repoBranchRules, ownerSwitches, repoSwitches
}

/// The markers that sync as records of their own. Dismissals are records of
/// their own too (`Dismissal`).
public enum SyncedMarker: String, CaseIterable, Sendable {
    case streakEndedSeen, startFresh, lastReviewPrompt
}

/// One dismissal: a card or banner dismissed, or an email marked "Not my
/// email" on the "commits didn't count" card.
public struct Dismissal: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// `SyncedMarkers.dismissedMessages`.
        case message
        /// `UserSettings.uncountedEmailsDismissed`.
        case email
    }

    public var kind: Kind
    public var id: String
    public var at: Date

    public init(kind: Kind, id: String, at: Date) {
        self.kind = kind
        self.id = id
        self.at = at
    }

    /// "message.<id>" as its kind and ID.
    static func split(_ key: String) -> (Kind, String)? {
        guard let dot = key.firstIndex(of: "."), let kind = Kind(rawValue: String(key[..<dot])) else { return nil }
        return (kind, String(key[key.index(after: dot)...]))
    }
}

/// A time that may not be set, as a record's payload.
struct OptionalTime: Codable, Equatable, Sendable {
    var at: Date?
}

/// One synced record as it travels: its name, and its value as JSON.
public struct SyncRecord: Equatable, Sendable {
    /// The payload format this version writes. A record with a higher one
    /// came from a newer version of the app: it is kept as it is, never
    /// read into this device's store and never overwritten.
    public static let format = 1

    public let name: SyncRecordName
    public let format: Int
    public let payload: Data

    public init(name: SyncRecordName, format: Int = SyncRecord.format, payload: Data) {
        self.name = name
        self.format = format
        self.payload = payload
    }

    /// Whether this version can read it.
    public var isReadable: Bool { format <= Self.format }

    /// A stable fingerprint of the payload, to tell whether a record changed
    /// since it was last synced.
    public var fingerprint: String { "\(format):\(String(SyncRecordName.fnv1a(payload), radix: 16))" }

    static func make<Value: Encodable>(_ name: SyncRecordName, _ value: Value) throws -> SyncRecord {
        SyncRecord(name: name, payload: try ContractCoding.modelEncoder().encode(value))
    }

    func value<Value: Decodable>(_: Value.Type) throws -> Value {
        try ContractCoding.decoder().decode(Value.self, from: payload)
    }
}
