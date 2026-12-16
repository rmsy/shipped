// AppGroupStorage.swift
import Foundation

/// Typed accessor over `UserDefaults(suiteName: appGroup)` shared between the
/// main app and all extension targets.
public final class AppGroupStorage: @unchecked Sendable {
    public static let defaultAppGroup = "group.me.isaacmoore.shipped"

    private enum Key {
        static let userLogin = "shipped.userLogin.v1"
        static let selection = "shipped.familySelection.v1"
        static let resetTime = "shipped.resetTimeOfDay.v1"
        static let installationIds = "shipped.installationIds.v1"
        static let apnsToken = "shipped.apnsToken.v1"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public convenience init(appGroup: String = AppGroupStorage.defaultAppGroup) {
        let store = UserDefaults(suiteName: appGroup) ?? .standard
        self.init(defaults: store)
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

    // MARK: Clear

    public func wipeAll() {
        for key in [
            Key.userLogin, Key.selection, Key.resetTime, Key.installationIds,
            Key.apnsToken,
        ] {
            defaults.removeObject(forKey: key)
        }
    }
}
