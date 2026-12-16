// LockState.swift
import Foundation

/// What the lock keeps for itself on this device, in the store: never
/// synced, and read by nothing else.
struct LockState: Codable, Equatable, Sendable {
    /// When onboarding finished on this device (`LockEnforcer.finishSetup`).
    /// Nothing locks before it, even with picks and a linked account.
    var setupFinishedAt: Date?
    /// The first day this device was found set up. Closing days starts here
    /// when no day has a record yet, since a day with no commits leaves
    /// none.
    var setUpSince: DayKey?
    /// The day end and zone the day-end schedule was last registered for.
    var schedule: DayEndSchedule.Registered?
}

extension StoreKey where Value == LockState {
    static var lockState: StoreKey { StoreKey(.device, "lock-state.json") { LockState() } }
}
