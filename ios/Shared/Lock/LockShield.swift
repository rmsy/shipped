// LockShield.swift
import Foundation
#if canImport(ManagedSettings) && canImport(FamilyControls)
import FamilyControls
import ManagedSettings
#endif

/// Puts the shield up or takes it down. The system one uses Screen Time's
/// ManagedSettings; tests use a fake.
protocol LockShield {
    /// Reads back `DeviceSetup.appSelection`.
    func read(_ picks: Data) -> PicksReading
    /// Shields everything `picks` holds, or clears the shield when `locked`
    /// is false or `picks` is `nil`. Doing it twice with the same state is
    /// harmless.
    func apply(locked: Bool, picks: Data?)
}

#if canImport(ManagedSettings) && canImport(FamilyControls)
/// The shield, in Shipped's own ManagedSettings store: picked apps, app
/// categories, web domains and web categories. Shipped itself is never
/// shielded: Screen Time exempts an app with Family Controls authorization
/// from its own shield.
struct ManagedSettingsShield: LockShield {
    /// The 0.1 app used the same name, so clearing it lifts a shield an old
    /// build left.
    static let storeName = "me.isaacmoore.shipped.shield"

    func read(_ picks: Data) -> PicksReading { LockPicks.read(picks) }

    func apply(locked: Bool, picks: Data?) {
        let store = ManagedSettingsStore(named: .init(Self.storeName))
        guard locked, let selection = picks.flatMap(LockPicks.selection(from:)) else {
            store.shield.applications = nil
            store.shield.applicationCategories = nil
            store.shield.webDomains = nil
            store.shield.webDomainCategories = nil
            return
        }
        let categories = selection.categoryTokens
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.applicationCategories = categories.isEmpty ? nil : .specific(categories)
        store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        store.shield.webDomainCategories = categories.isEmpty ? nil : .specific(categories)
    }
}
#endif
