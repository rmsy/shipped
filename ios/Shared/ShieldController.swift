// ShieldController.swift
import Foundation
#if canImport(ManagedSettings)
import ManagedSettings
import FamilyControls
#endif

/// Decision returned by `ShieldController.syncDecision(...)`. Pure enum so
/// the behavior can be unit-tested without the Family Controls entitlement,
/// which isn't available under XCTest on a simulator.
public enum ShieldSyncAction: Equatable, Sendable {
    /// Goal is met — clear any active shield.
    case clear
    /// Goal is not met and the user has a shielded-apps selection — apply it.
    case apply
    /// Goal is not met but the user hasn't picked any apps to shield yet.
    case noopNoSelection
}

/// Thin protocol on top of `ShieldController.sync(storage:)` so callers
/// (e.g. `StateMutator`, `Reconciler`) can be unit-tested with a mock.
/// Returns whether the goal is currently met, so callers can skip a
/// redundant `GoalEvaluator.isMet` evaluation on the next line.
public protocol ShieldSyncing: Sendable {
    @discardableResult
    func sync(storage: AppGroupStorage) -> Bool
}

/// Thin wrapper around `ManagedSettingsStore.shared.shield.applications`.
/// The storefront API is guarded by `canImport` so the SharedKit tests
/// (which run on the simulator but may not have Family Controls entitlement
/// active) still compile against the module.
public struct ShieldController: Sendable {
    public static let storeName = "me.isaacmoore.shipped.shield"

    public init() {}

    /// Pure decision — testable without Family Controls.
    public static func syncDecision(goal: Goal,
                                    progress: DailyProgress,
                                    hasSelection: Bool) -> ShieldSyncAction {
        if GoalEvaluator.isMet(goal: goal, progress: progress) {
            return .clear
        }
        return hasSelection ? .apply : .noopNoSelection
    }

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

    /// Reconciles shield state with the current goal/progress. If the goal is
    /// met, the shield is cleared; otherwise the user's persisted selection is
    /// re-applied. Returns `true` iff the goal is currently met.
    @discardableResult
    public func sync(storage: AppGroupStorage) -> Bool {
        let decision = Self.syncDecision(
            goal: storage.goal,
            progress: storage.dailyProgress,
            hasSelection: storage.shieldedAppsSelection != nil
        )
        switch decision {
        case .clear:
            clear()
            return true
        case .apply:
            if let data = storage.shieldedAppsSelection,
               let selection = try? Self.selectionDecoder.decode(FamilyActivitySelection.self, from: data) {
                apply(selection: selection)
            }
            return false
        case .noopNoSelection:
            return false
        }
    }

    private static let selectionDecoder = JSONDecoder()
    #endif
}

#if canImport(ManagedSettings)
extension ShieldController: ShieldSyncing {}
#endif
