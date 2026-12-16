// StoreSource.swift
import Foundation
import SharedKit

/// The app's data source: the shared store in the app group, which the
/// extensions write to as well.
///
/// A stub until #94: `SharedStore.open()` throws, so loading fails and the
/// app shows what a new install shows, even after setup. #94 fills the
/// snapshot and the writes from the store, and `changes()` from its change
/// announcements. "Setup finished" is the app's own and kept on this
/// device: it is saved now, and read back once the store opens.
@MainActor
final class StoreSource: AppDataSource {
    static let ticket = 94
    private static let setupFinishedKey = "setupFinished"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var now: Date { Date() }
    var timeZone: TimeZone { .current }

    func load() throws -> AppSnapshot {
        // Throws NotImplemented until #94, which reads the rest from it.
        _ = try SharedStore.open()
        var snapshot = AppSnapshot.empty
        snapshot.setupFinished = defaults.bool(forKey: Self.setupFinishedKey)
        return snapshot
    }

    func save(_ change: StoreChange) throws {
        switch change {
        case .setupFinished:
            defaults.set(true, forKey: Self.setupFinishedKey)
        case .settings, .device, .syncedMarkers, .passUse:
            throw NotImplemented("StoreSource.save", ticket: Self.ticket)
        }
    }

    func refresh() async {
        // Quiet when they fail: background refresh and the shield's button
        // try again.
        try? await CatchUp.run()
        _ = try? LockEnforcer.run(.appOpen)
    }

    func changes() -> AsyncStream<Void> {
        // Nothing announces changes until #94; AppDelegate's silent push
        // and the return to the foreground reload the model meanwhile.
        AsyncStream { _ in }
    }
}
