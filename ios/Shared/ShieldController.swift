// ShieldController.swift
import Foundation
#if canImport(ManagedSettings)
import ManagedSettings
import FamilyControls
#endif

/// Thin wrapper around `ManagedSettingsStore`'s shield. Whether to shield is
/// no longer decided here: that is `LockDecision`, and `LockEnforcer`
/// replaces this type (#98).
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

    /// Clears all shield rules.
    public func clear() {
        let store = ManagedSettingsStore(named: .init(Self.storeName))
        store.shield.applications = nil
        store.shield.applicationCategories = nil
    }
    #endif
}
