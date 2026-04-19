// AppGroupStorage.swift
import Foundation

/// Typed accessor over `UserDefaults(suiteName: appGroup)` shared between the
/// main app and all extension targets.
public final class AppGroupStorage: @unchecked Sendable {
    public static let defaultAppGroup = "group.me.isaacmoore.shipped"

    private enum Key {
        static let goal = "shipped.goal.v1"
        static let filter = "shipped.filter.v1"
        static let filterV2 = "shipped.filter.v2"
        static let progress = "shipped.dailyProgress.v1"
        static let userLogin = "shipped.userLogin.v1"
        static let selection = "shipped.familySelection.v1"
        static let resetTime = "shipped.resetTimeOfDay.v1"
        static let installationIds = "shipped.installationIds.v1"
        static let apnsToken = "shipped.apnsToken.v1"
        static let preferences = "shipped.userPreferences.v1"
    }

    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder.dateDecodingStrategy = .iso8601
    }

    public convenience init(appGroup: String = AppGroupStorage.defaultAppGroup) {
        let store = UserDefaults(suiteName: appGroup) ?? .standard
        self.init(defaults: store)
    }

    // MARK: Goal

    public var goal: Goal {
        get { readCodable(Key.goal) ?? .default }
        set { writeCodable(newValue, key: Key.goal) }
    }

    // MARK: Filter

    public var filter: Filter {
        get { readCodable(Key.filter) ?? .empty }
        set { writeCodable(newValue, key: Key.filter) }
    }

    // MARK: FilterV2 (UI-facing, translates to `filter` for evaluators)

    /// UI-facing filter. Reads fall through to the legacy `filter` when no v2
    /// value is stored, so existing installs keep working.
    public var filterV2: FilterV2 {
        get {
            if let stored: FilterV2 = readCodable(Key.filterV2) { return stored }
            return FilterV2.fromLegacy(filter)
        }
        set { writeCodable(newValue, key: Key.filterV2) }
    }

    // MARK: UserPreferences

    public var userPreferences: UserPreferences {
        get { readCodable(Key.preferences) ?? .default }
        set { writeCodable(newValue, key: Key.preferences) }
    }

    // MARK: DailyProgress

    public var dailyProgress: DailyProgress {
        get { readCodable(Key.progress) ?? .zero }
        set { writeCodable(newValue, key: Key.progress) }
    }

    // MARK: User login

    public var userLogin: String? {
        get { defaults.string(forKey: Key.userLogin) }
        set { defaults.set(newValue, forKey: Key.userLogin) }
    }

    // MARK: FamilyActivitySelection

    /// Stored as opaque `Data` (the caller encodes the framework type).
    public var shieldedAppsSelection: Data? {
        get { defaults.data(forKey: Key.selection) }
        set { defaults.set(newValue, forKey: Key.selection) }
    }

    // MARK: Reset time

    /// Minutes since local midnight when the day resets (default: 04:00).
    public var resetTimeOfDayMinutes: Int {
        get {
            if defaults.object(forKey: Key.resetTime) == nil { return 4 * 60 }
            return defaults.integer(forKey: Key.resetTime)
        }
        set { defaults.set(newValue, forKey: Key.resetTime) }
    }

    // MARK: Installations

    public var installationIds: [Int] {
        get { (defaults.array(forKey: Key.installationIds) as? [Int]) ?? [] }
        set { defaults.set(newValue, forKey: Key.installationIds) }
    }

    // MARK: APNs token

    public var apnsToken: String? {
        get { defaults.string(forKey: Key.apnsToken) }
        set { defaults.set(newValue, forKey: Key.apnsToken) }
    }

    // MARK: Raw UserDefaults (for DedupRing etc.)

    public var underlyingDefaults: UserDefaults { defaults }

    // MARK: Clear

    public func wipeAll() {
        for key in [
            Key.goal, Key.filter, Key.filterV2, Key.progress, Key.userLogin,
            Key.selection, Key.resetTime, Key.installationIds, Key.apnsToken,
            Key.preferences,
        ] {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: Codable helpers

    private func readCodable<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private func writeCodable<T: Encodable>(_ value: T, key: String) {
        do {
            let data = try encoder.encode(value)
            defaults.set(data, forKey: key)
        } catch {
            assertionFailure("AppGroupStorage encode failed for \(key): \(error)")
        }
    }
}
