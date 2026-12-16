// FakeStore.swift
// Debug builds only: previews, tests and the scene launcher.
#if DEBUG
import Foundation
import SharedKit

/// A data source held in memory, starting from a fixture, with a fixed
/// clock. Writes change it and announce the change, as the store would.
@MainActor
final class FakeStore: AppDataSource {
    private(set) var snapshot: AppSnapshot
    let now: Date
    let timeZone: TimeZone
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]

    init(_ snapshot: AppSnapshot, now: Date, timeZone: TimeZone) {
        self.snapshot = snapshot
        self.now = now
        self.timeZone = timeZone
    }

    convenience init(_ fixture: Fixture, timeZone: TimeZone = .current) {
        let now = Fixture.now(in: timeZone)
        self.init(fixture.snapshot(now: now, timeZone: timeZone), now: now, timeZone: timeZone)
    }

    func load() throws -> AppSnapshot { snapshot }

    func save(_ change: StoreChange) throws {
        switch change {
        case .settings(let settings): snapshot.settings = settings
        case .device(let device): snapshot.device = device
        case .syncedMarkers(let markers): snapshot.syncedMarkers = markers
        case .passUse(let use): snapshot.passUses.append(use)
        case .recapSeen(let day, let date):
            if let index = snapshot.days.firstIndex(where: { $0.day == day }) {
                if snapshot.days[index].recapSeenAt == nil { snapshot.days[index].recapSeenAt = date }
            } else {
                snapshot.days.append(DayRecord(day: day, recapSeenAt: date))
            }
        case .setupFinished: snapshot.setupFinished = true
        }
        announce()
    }

    /// Replaces the data, as another process writing would.
    func replace(_ snapshot: AppSnapshot) {
        self.snapshot = snapshot
        announce()
    }

    /// Fixtures never reach the network.
    func refresh() async {}

    func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        return stream
    }

    private func announce() {
        for listener in listeners.values { listener.yield() }
    }
}
#endif
