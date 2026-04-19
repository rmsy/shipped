// StateMutator.swift
import Foundation

/// Single choke-point for "change stored state + keep the shield consistent".
///
/// Any write that can flip `GoalEvaluator.isMet(goal, progress)` or alter the
/// shielded-apps selection MUST go through this type, so the shield state
/// can never drift from the goal-met decision. The UI layer (`AppState`,
/// `AppPickerView`) and the silent-push / reconcile paths all route through
/// the same invariant.
public struct StateMutator: Sendable {
    private let storage: AppGroupStorage
    private let shieldSyncer: ShieldSyncing

    public init(storage: AppGroupStorage, shieldSyncer: ShieldSyncing) {
        self.storage = storage
        self.shieldSyncer = shieldSyncer
    }

    /// Persists a new `Goal` and re-syncs the shield. If the change flips
    /// `isMet`, the shield is cleared or re-applied accordingly.
    public func setGoal(_ goal: Goal) {
        storage.goal = goal
        shieldSyncer.sync(storage: storage)
    }

    /// Persists a new `Filter` and re-syncs the shield. The filter doesn't
    /// change already-counted progress (counts are materialized at push /
    /// reconcile time), but we keep the sync call for symmetry and future-
    /// proofing: any caller can rely on "mutation → shield resolved".
    public func setFilter(_ filter: Filter) {
        storage.filter = filter
        shieldSyncer.sync(storage: storage)
    }

    /// Persists the UI-facing `FilterV2`, translates it to the legacy `Filter`
    /// shape that `FilterEvaluator` / `Reconciler` consume, and re-syncs the
    /// shield. Keeping both stored lets the UI round-trip the richer shape
    /// while the evaluation path stays on the simpler include/exclude sets.
    public func setFilterV2(_ filter: FilterV2) {
        storage.filterV2 = filter
        storage.filter = filter.toLegacy()
        shieldSyncer.sync(storage: storage)
    }

    /// Persists user preferences (palette + appearance). No shield sync
    /// needed; purely presentational.
    public func setUserPreferences(_ prefs: UserPreferences) {
        storage.userPreferences = prefs
    }

    /// Persists a new `FamilyActivitySelection` (as Codable `Data`) and
    /// re-syncs the shield. If the goal is already met, the new selection
    /// stays cleared; otherwise it's applied immediately.
    public func setShieldedAppsSelection(_ data: Data) {
        storage.shieldedAppsSelection = data
        shieldSyncer.sync(storage: storage)
    }
}
