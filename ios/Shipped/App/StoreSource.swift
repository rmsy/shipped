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
    private var opened: SharedStore?

    init(defaults: UserDefaults = .standard, open: @escaping () throws -> SharedStore = { try SharedStore.open() }) {
        self.defaults = defaults
        self.open = open
    }

    var now: Date { Date() }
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
        return AppSnapshot(
            settings: try store.read(.settings),
            days: try store.dayKeys().map { try store.read(.day($0)) },
            passUses: try store.read(.passUses),
            subscription: try store.read(.subscription),
            device: try store.read(.deviceSetup),
            deviceMarkers: try store.read(.deviceMarkers),
            syncedMarkers: try store.read(.syncedMarkers),
            setupFinished: defaults.bool(forKey: Self.setupFinishedKey)
        )
    }

    /// Each change replaces its part of the store under the store's lock.
    func save(_ change: StoreChange) throws {
        switch change {
        case .settings(let settings):
            try store().update(.settings) { $0 = settings }
        case .device(let device):
            try store().update(.deviceSetup) { $0 = device }
        case .syncedMarkers(let markers):
            try store().update(.syncedMarkers) { $0 = markers }
        case .passUse(let use):
            try store().update(.passUses) { uses in
                if !uses.contains(use) { uses.append(use) }
            }
        case .setupFinished:
            defaults.set(true, forKey: Self.setupFinishedKey)
        }
    }

    func refresh() async {
        // Quiet when they fail: background refresh and the shield's button
        // try again.
        try? await CatchUp.run()
        _ = try? LockEnforcer.run(.appOpen)
    }

    /// Yields each time the store announces a change, from this process or
    /// another. Yields nothing while the store can't be opened.
    func changes() -> AsyncStream<Void> {
        guard let store = try? store() else { return AsyncStream { _ in } }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let observer = NotificationCenter.default.addObserver(
            forName: SharedStore.didChange, object: store, queue: nil
        ) { _ in
            continuation.yield()
        }
        continuation.onTermination = { _ in NotificationCenter.default.removeObserver(observer) }
        return stream
    }
}
