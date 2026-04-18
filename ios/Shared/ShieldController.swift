// ShieldController.swift
import Foundation
#if canImport(ManagedSettings)
import ManagedSettings
import FamilyControls
#endif

/// Thin wrapper around `ManagedSettingsStore.shared.shield.applications`.
/// The whole API is guarded by `canImport` so the SharedKit tests (which run
/// on the simulator but may not have Family Controls entitlement active)
/// still compile against the module.
public struct ShieldController: Sendable {
    public static let storeName = "me.isaacmoore.shipped.shield"

    public init() {}

    #if canImport(ManagedSettings)
    /// Applies a `FamilyActivitySelection`'s application tokens as the
    /// currently shielded set.
    public func apply(selection: FamilyActivitySelection) {
        let store = ManagedSettingsStore(named: .init(Self.storeName))
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.applicationCategories = selection.categoryTokens.isEmpty
            ? nil
            : .specific(selection.categoryTokens)
    }

    /// Clears all shield rules — called when the user newly hits their goal.
    public func clear() {
        let store = ManagedSettingsStore(named: .init(Self.storeName))
        store.shield.applications = nil
        store.shield.applicationCategories = nil
    }
    #endif
}
