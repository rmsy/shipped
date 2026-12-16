// GoShipActivation.swift
import Foundation

/// The funnel's one activation event: the first real commit counted on Go
/// ship. Logged once per install; on fixture data, where analytics are
/// off, nothing is logged or saved.
struct GoShipActivation {
    let defaults: UserDefaults
    static let key = "onboarding.activationLogged"

    static let live = GoShipActivation(defaults: .standard)

    /// Today's count changed to `count`.
    @MainActor func counted(_ count: Int) {
        guard Analytics.isEnabled,
              Self.shouldLog(count: count, alreadyLogged: defaults.bool(forKey: Self.key)) else { return }
        defaults.set(true, forKey: Self.key)
        Analytics.log(.activated)
    }

    /// Once, when something has counted.
    static func shouldLog(count: Int, alreadyLogged: Bool) -> Bool {
        count > 0 && !alreadyLogged
    }
}
