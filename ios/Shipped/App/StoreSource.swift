// StoreSource.swift
import Foundation
import SharedKit

/// The app's data source: the shared store in the app group, which the
/// extensions write to as well. "Setup finished" is the app's own and kept
/// on this device, in its own defaults.
@MainActor
final class StoreSource: AppDataSource {
    private static let setupFinishedKey = "setupFinished"

    private let defaults: UserDefaults
    private let open: () throws -> SharedStore
    private let reportState: @Sendable (SharedStore) async -> Void
    private let screenTimeAllowed: @MainActor () -> Bool
    private let sleep: @MainActor (Duration) async throws -> Void
    private var opened: SharedStore?
    /// The device setup as last loaded: a device save is refused if the
    /// store's differs.
    private var loadedDevice: DeviceSetup?

    /// `reportState` tells the Worker the device's state after a settings
    /// change, `screenTimeAllowed` reads iOS's Screen Time access and
    /// `sleep` waits between its reads; tests pass their own.
    init(defaults: UserDefaults = .standard, open: @escaping () throws -> SharedStore = { try SharedStore.open() },
         reportState: @escaping @Sendable (SharedStore) async -> Void = { await Ingest.reportState(store: $0) },
         screenTimeAllowed: @escaping @MainActor () -> Bool = { LiveSetupSystem.shared.isScreenTimeAllowed },
         sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.defaults = defaults
        self.open = open
        self.reportState = reportState
        self.screenTimeAllowed = screenTimeAllowed
        self.sleep = sleep
    }

    var now: Date { Date() }
    private var setupFinished: Bool { defaults.bool(forKey: Self.setupFinishedKey) }
    var timeZone: TimeZone { .current }

    /// The store, opened on first use. A failed open is tried again next
    /// time.
    private func store() throws -> SharedStore {
        if let opened { return opened }
        let store = try open()
        opened = store
        return store
    }

    func load() throws -> AppSnapshot {
        let store = try store()
        let snapshot = AppSnapshot(
            settings: try store.read(.settings),
            days: try store.dayKeys().compactMap { day -> DayRecord? in
                // A day from a newer version of the app is left out; the
                // store reports it.
                do {
                    return try store.read(.day(day))
                } catch SharedStoreError.newerFormat {
                    return nil
                }
            },
            passUses: try store.read(.passUses),
            repoCatalog: try readRepoCatalog(store),
            subscription: try store.read(.subscription),
            device: try store.read(.deviceSetup),
            deviceMarkers: try store.read(.deviceMarkers),
            syncedMarkers: try store.read(.syncedMarkers),
            setupFinished: setupFinished
        )
        loadedDevice = snapshot.device
        return snapshot
    }

    /// The repo list, or an empty one while it is from a newer version of
    /// the app: it only fills in values on screens, so it doesn't fail the
    /// load.
    private func readRepoCatalog(_ store: SharedStore) throws -> RepoCatalog {
        do {
            return try store.read(.repoCatalog)
        } catch SharedStoreError.newerFormat {
            return RepoCatalog()
        }
    }

    /// Each change is written under the store's lock, so a screen's copy,
    /// read at the last load, never undoes a write made since (another
    /// process, iCloud, or the app's own background work):
    ///
    /// - Settings and synced markers merge into the stored ones by the
    ///   rules iCloud merges them by (`Merge.settings`, `Merge.markers`):
    ///   each setting keeps its latest change, so what the screen changed,
    ///   stamped then, wins over the older value, and what changed elsewhere
    ///   since the load wins over the screen's stale copy.
    /// - Device setup carries no change times, so it is replaced only if it
    ///   is as loaded; otherwise this throws `ChangedElsewhere`, and the
    ///   model reloads and tries once more (`AppModel.changeDevice`).
    func save(_ change: StoreChange) throws {
        switch change {
        case .settings(let settings):
            try store().update(.settings) { $0 = Merge.settings($0, settings) }
        case .device(let device):
            try store().update(.deviceSetup) { current in
                if let loadedDevice, current != loadedDevice { throw ChangedElsewhere() }
                current = device
            }
        case .syncedMarkers(let markers):
            try store().update(.syncedMarkers) { $0 = Merge.markers($0, markers) }
        case .passUse(let use):
            try store().update(.passUses) { uses in
                if !uses.contains(use) { uses.append(use) }
            }
        case .setupFinished:
            // The lock reads its own copy, which the extensions can see.
            try LockEnforcer.finishSetup(store: store())
            defaults.set(true, forKey: Self.setupFinishedKey)
        case .recapSeen(let day, let at):
            // Keeps the first time, so a second device's later open
            // doesn't move it.
            try store().update(.day(day)) { record in
                if record.recapSeenAt.map({ at < $0 }) ?? true { record.recapSeenAt = at }
            }
        }
        // A change to settings, picks or the pass can lock or unlock now.
        guard let store = try? self.store() else { return }
        _ = try? LockEnforcer.run(.settingsChanged, store: store)
        // A new goal, day end or days off can meet today's goal or undo
        // it, which the Worker should know before the next commit arrives.
        // It sends only what changed.
        if case .settings = change {
            let reportState = reportState
            Task { await reportState(store) }
        }
    }

    /// Something else changed the device setup a screen meant to save.
    struct ChangedElsewhere: Error {}

    /// Catches up and reads Screen Time access side by side. The lock
    /// decides after the catch-up, as it always has, and also as soon as
    /// the Screen Time read saves a change, so neither waits on the other:
    /// a slow network doesn't hold back a change of access, and the settle
    /// reads don't hold back the catch-up. Each decision reads what is
    /// saved then.
    func refresh() async {
        // Quiet when they fail: background refresh and the shield's button
        // try the catch-up again, the next return the Screen Time save.
        async let caughtUp: Void = catchUpThenLock()
        if await saveScreenTimeAccess() { decideLock() }
        await caughtUp
    }

    private func catchUpThenLock() async {
        _ = try? await CatchUp.run()
        decideLock()
    }

    private func decideLock() {
        _ = try? LockEnforcer.run(.appOpen, store: store())
    }

    /// Saves iOS's Screen Time access in the device setup when it differs
    /// from what was saved (`ScreenTimeAccessCheck`); true once it saved.
    /// Only that field changes, under the store's lock.
    private func saveScreenTimeAccess() async -> Bool {
        // Before setup finished nothing is saved, so nothing is read.
        guard setupFinished, let store = try? self.store() else { return false }
        guard let allowed = await ScreenTimeAccessCheck.change(
            saved: try? store.read(.deviceSetup).screenTimeAllowed, setupFinished: true,
            systemAllows: screenTimeAllowed, sleep: sleep
        ) else { return false }
        do {
            try store.update(.deviceSetup) { $0.screenTimeAllowed = allowed }
            return true
        } catch {
            return false
        }
    }

    /// Yields each time the store announces a change, from this process or
    /// another. It listens to any store, so it works even if the store opens
    /// only after it starts: the app opens just the one.
    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let observer = NotificationCenter.default.addObserver(
            forName: SharedStore.didChange, object: nil, queue: nil
        ) { _ in
            continuation.yield()
        }
        continuation.onTermination = { _ in NotificationCenter.default.removeObserver(observer) }
        return stream
    }
}
