// StoreKey.swift
import Foundation

/// Which side of the store a value lives on. Synced values go to iCloud
/// (#105) and the other devices; device values never leave this device. Each
/// side has its own folder and its own change announcements, so sync can
/// watch one without touching the other.
public enum StoreDomain: String, Codable, CaseIterable, Sendable {
    /// Day records, settings (linked accounts among them), pass use, the
    /// synced markers and the repo catalog.
    case synced
    /// This device's setup and markers, the subscription state, and the
    /// store's own problem reports.
    case device
}

/// One value in the store: where it lives, and what reading it gives before
/// anything was written.
public struct StoreKey<Value: Codable & Equatable & Sendable>: Sendable {
    public let domain: StoreDomain
    /// The file, inside the domain's folder.
    public let file: String
    /// The day, for a day record.
    let day: DayKey?
    let initial: @Sendable () -> Value
    /// Refuses a write, given the value on disk and the new one.
    let check: (@Sendable (_ old: Value, _ new: Value) throws -> Void)?

    init(_ domain: StoreDomain, _ file: String, day: DayKey? = nil,
         check: (@Sendable (Value, Value) throws -> Void)? = nil,
         initial: @escaping @Sendable () -> Value) {
        self.domain = domain
        self.file = file
        self.day = day
        self.check = check
        self.initial = initial
    }

    /// The file's path inside the store's folder.
    var path: String { "\(domain.rawValue)/\(file)" }
}

/// Where day records live: `synced/days/<day>.json`.
enum DayFiles {
    static let folder = "days"
    static let path = "\(StoreDomain.synced.rawValue)/\(folder)"

    static func name(_ day: DayKey) -> String { "\(day.rawValue).json" }

    /// The day a file in the folder holds, or `nil` for anything else, such
    /// as a corrupt file set aside.
    static func day(_ name: String) -> DayKey? {
        guard name.hasSuffix(".json") else { return nil }
        return DayKey(rawValue: String(name.dropLast(".json".count)))
    }
}

// MARK: - Synced

extension StoreKey where Value == DayRecord {
    /// One day's record. Each day is its own file, so reading today never
    /// loads the rest of the history. Add-only: a write may add commits or
    /// raise a weight, never drop a commit or lower a weight.
    public static func day(_ day: DayKey) -> StoreKey {
        StoreKey(.synced, "\(DayFiles.folder)/\(DayFiles.name(day))", day: day,
                 check: { old, new in try AddOnly.check(old: old, new: new, day: day) },
                 initial: { DayRecord(day: day) })
    }
}

extension StoreKey where Value == UserSettings {
    /// Everything the user sets, linked accounts included.
    public static var settings: StoreKey { StoreKey(.synced, "settings.json") { UserSettings.initial } }
}

extension StoreKey where Value == [PassUse] {
    public static var passUses: StoreKey { StoreKey(.synced, "pass-uses.json") { [] } }
}

extension StoreKey where Value == SyncedMarkers {
    public static var syncedMarkers: StoreKey { StoreKey(.synced, "markers.json") { SyncedMarkers() } }
}

extension StoreKey where Value == RepoCatalog {
    public static var repoCatalog: StoreKey { StoreKey(.synced, "repo-catalog.json") { RepoCatalog() } }
}

// MARK: - This device

extension StoreKey where Value == DeviceSetup {
    /// How this device is set up. Opening the store saves one, with a new
    /// device ID, if there is none, so the ID stays the same in every
    /// process.
    public static var deviceSetup: StoreKey {
        StoreKey(.device, "setup.json") { DeviceSetup(deviceID: UUID()) }
    }
}

extension StoreKey where Value == DeviceMarkers {
    public static var deviceMarkers: StoreKey { StoreKey(.device, "markers.json") { DeviceMarkers() } }
}

extension StoreKey where Value == SubscriptionState? {
    /// `nil` until RevenueCat was first read.
    public static var subscription: StoreKey { StoreKey(.device, "subscription.json") { nil } }
}

extension StoreKey where Value == [StoreProblem] {
    /// Problems the store met, kept until the app reports them.
    static var problems: StoreKey { StoreKey(.device, "problems.json") { [] } }
}

/// The rule that keeps a day's counted commits from shrinking: whatever
/// wrote last, a commit once counted stays counted, at its highest weight.
enum AddOnly {
    static func check(old: DayRecord, new: DayRecord, day: DayKey) throws {
        guard new.day == day else {
            throw SharedStoreError.wrongDay(file: day, record: new.day)
        }
        let weights = Dictionary(new.commits.map { ($0.id, $0.weight) }, uniquingKeysWith: max)
        for commit in old.commits {
            guard let weight = weights[commit.id], weight >= commit.weight else {
                throw SharedStoreError.notAddOnly(day: day, commit: commit.id)
            }
        }
    }
}
