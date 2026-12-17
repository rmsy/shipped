// GoShipActivation.swift
import Foundation

/// The funnel's one activation event: the first real commit counted after
/// onboarding reached Go ship on this device, whichever screen is showing.
/// Go ship and `AppModel` both report today's count here and share one
/// flag, so it is logged once per install. A device set up through the
/// second-device flow never logs it, since its user activated elsewhere. On
/// fixture data, where analytics are off, nothing is logged or saved.
struct GoShipActivation {
    let defaults: UserDefaults
    static let key = "onboarding.activationLogged"

    static let live = GoShipActivation(defaults: .standard)

    /// Today's count changed to `count`.
    @MainActor func counted(_ count: Int) {
        guard Analytics.isEnabled, claim(count) else { return }
        Analytics.log(.activated)
    }

    /// Saves the flag the first time `count` is above zero after the
    /// paywall finished on this device, and says whether this was that
    /// time. The progress is read only while the flag is still unset.
    func claim(_ count: Int) -> Bool {
        guard count > 0, !defaults.bool(forKey: Self.key),
              OnboardingProgressStore(defaults: defaults).load().completed.contains(.paywall) else { return false }
        defaults.set(true, forKey: Self.key)
        return true
    }
}
