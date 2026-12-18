// AppDataSource.swift
import Foundation
import SharedKit

/// Everything screens read, as the store holds it at one moment. Plain
/// contract types: what they mean is worked out in `AppModel`.
struct AppSnapshot: Equatable, Sendable {
    var settings: UserSettings
    /// Every day record kept, oldest first.
    var days: [DayRecord]
    var passUses: [PassUse]
    /// The orgs, accounts and repos GitHub listed for the linked accounts,
    /// synced; empty until a device first reads it.
    var repoCatalog: RepoCatalog
    var subscription: SubscriptionState?
    /// The subscription's plan, on a fixture only: the store doesn't hold
    /// it, and in the app `AppModel.plan` reads it from `Subscriptions`.
    var plan: CurrentPlan?
    /// This device's setup; `nil` before it is made on first launch.
    var device: DeviceSetup?
    var deviceMarkers: DeviceMarkers
    var syncedMarkers: SyncedMarkers
    /// Whether this device has finished onboarding or the second-device
    /// setup. Kept on this device only.
    var setupFinished: Bool

    static let empty = AppSnapshot(
        settings: .initial,
        days: [],
        passUses: [],
        repoCatalog: RepoCatalog(),
        subscription: nil,
        device: nil,
        deviceMarkers: DeviceMarkers(),
        syncedMarkers: SyncedMarkers(),
        setupFinished: false
    )

    /// Linked accounts, without removed ones.
    var activeAccounts: [LinkedAccount] { settings.accounts.filter { $0.removedAt == nil } }
}

/// A write a screen asks the model for. Each replaces one part of the
/// snapshot; the store merges it under its lock.
enum StoreChange: Equatable, Sendable {
    case settings(UserSettings)
    case device(DeviceSetup)
    case syncedMarkers(SyncedMarkers)
    case passUse(PassUse)
    /// Today's recap was seen (#113). Sets the day record's `recapSeenAt`
    /// unless it is already set; synced, so other devices don't play it.
    case recapSeen(DayKey, at: Date)
    /// This device finished onboarding or the second-device setup.
    case setupFinished
}

/// Where `AppModel` reads from: the shared store in the app (`StoreSource`),
/// or a fixture (`FakeStore`) in previews, tests and the scene launcher.
@MainActor
protocol AppDataSource: AnyObject {
    /// The time screens treat as now. A fixture fixes it.
    var now: Date { get }
    var timeZone: TimeZone { get }

    func load() throws -> AppSnapshot
    func save(_ change: StoreChange) throws
    /// Yields each time the data changes, in this process or another.
    func changes() -> AsyncStream<Void>
    /// Brings the data up to date from outside, as on returning to the
    /// foreground: catch up from the Worker and decide the lock.
    func refresh() async
}
