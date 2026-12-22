// WidgetRefreshTests.swift
import XCTest
@testable import SharedKit

final class WidgetRefreshTests: StoreTestCase {
    /// Counts reloads.
    private final class Reloads: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func add() { lock.withLock { value += 1 } }
    }

    /// Tuesday, December 15 2026, around 3 PM UTC; the store helpers'
    /// commits arrive at the same time.
    private var today: DayKey { get throws { try day("2026-12-15") } }

    /// A store with the refresh installed, its settings saved, and the
    /// reloads so far forgotten.
    private func refreshedStore(goal: Int = 3) throws -> (SharedStore, Reloads) {
        let store = try makeStore()
        let reloads = Reloads()
        WidgetRefresh.install(on: store, now: { [t0] in t0 }, timeZone: { TimeZone(identifier: "UTC") ?? .current },
                              reload: { reloads.add() })
        try store.write { transaction in
            try transaction.write(.settings, try self.settings(goal: goal))
            try transaction.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .goalNotMet) }
        }
        XCTAssertEqual(reloads.count, 1, "the first write in a process reloads")
        return (store, reloads)
    }

    private func settings(goal: Int) throws -> UserSettings {
        var settings = UserSettings.initial
        settings.goal = Stamped(goal, changedAt: t0)
        settings.countingDays = .initial(try XCTUnwrap(CountingDays(Set(Weekday.allCases))))
        settings.accounts = [LinkedAccount(id: 406_387, login: "rmsy", linkedAt: t0.addingTimeInterval(-86_400),
                                           changedAt: t0)]
        return settings
    }

    func testACountedCommitReloads() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.day(try today)) { $0.commits.append(try self.commit(1)) }
        XCTAssertEqual(reloads.count, 2)
        try store.update(.day(try today)) { $0.commits.append(try self.commit(2)) }
        XCTAssertEqual(reloads.count, 3)
    }

    func testACommitThatDoesNotCountReloadsNothing() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.settings) { $0.repoSwitches["rmsy/shipped"] = Stamped(false, changedAt: self.t0) }
        XCTAssertEqual(reloads.count, 2)
        try store.update(.day(try today)) { $0.commits.append(try self.commit(1)) }
        XCTAssertEqual(reloads.count, 2, "the count is still 0")
    }

    func testTheGoalReloads() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.settings) { $0.goal = Stamped(4, changedAt: self.t0) }
        XCTAssertEqual(reloads.count, 2)
    }

    func testAnySettingReloads() throws {
        // Which days count can change the streak without changing today.
        let (store, reloads) = try refreshedStore()
        let weekdays = Stamped(CountingDays.weekdays, changedAt: t0)
        try store.update(.settings) { $0.countingDays = weekdays }
        XCTAssertEqual(reloads.count, 2)
    }

    func testAWriteAfterAnotherProcessWroteReloads() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0 }
        XCTAssertEqual(reloads.count, 1)
        // Another process wrote, and may have reloaded with another face.
        NotificationCenter.default.post(name: SharedStore.didChange, object: store, userInfo: [
            SharedStore.Change.userInfoKey: SharedStore.Change(origin: .otherProcess, domains: [.device]),
        ])
        try store.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0.addingTimeInterval(60) }
        XCTAssertEqual(reloads.count, 2)
        try store.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0.addingTimeInterval(120) }
        XCTAssertEqual(reloads.count, 2)
    }

    func testTheLockReasonReloadsOnlyWhenItChangesTheFace() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .reconnect) }
        XCTAssertEqual(reloads.count, 1, "still locked, with the same progress")
        try store.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .passRunning) }
        XCTAssertEqual(reloads.count, 2, "a running pass opens the apps before the goal")
        try store.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .goalNotMet) }
        XCTAssertEqual(reloads.count, 3, "the pass ended")
        try store.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .subscriptionEnded) }
        XCTAssertEqual(reloads.count, 4)
        try store.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .notSetUp) }
        XCTAssertEqual(reloads.count, 5)
    }

    func testOtherMarkersReloadNothing() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0 }
        try store.update(.syncedMarkers) { $0.lastReviewPromptAt = self.t0 }
        try store.update(.subscription) { $0 = SubscriptionState(status: .active, checkedAt: self.t0) }
        XCTAssertEqual(reloads.count, 1)
    }

    func testAnEarlierDayReloads() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.day(try day("2026-12-14"))) { $0.goalMetAt = self.t0 }
        XCTAssertEqual(reloads.count, 2, "it can change the streak")
    }

    func testStartingFreshReloads() throws {
        let (store, reloads) = try refreshedStore()
        try store.update(.syncedMarkers) { $0.startFresh = StartFresh.marker(from: try self.today, at: self.t0) }
        XCTAssertEqual(reloads.count, 2, "it hides the days before today")
        try store.update(.syncedMarkers) { $0.startFresh = Stamped(nil, changedAt: self.t0.addingTimeInterval(60)) }
        XCTAssertEqual(reloads.count, 3, "it shows them again")
    }

    func testStartingFreshOnAnotherDeviceReloadsOnce() throws {
        let (store, reloads) = try refreshedStore()
        let record = try SyncRecord.make(.marker(.startFresh), StartFresh.marker(from: try today, at: t0))
        _ = try SyncReplica(store: store).merge([record])
        XCTAssertEqual(try store.read(.syncedMarkers).startFresh.value, try today)
        XCTAssertEqual(reloads.count, 2)
        _ = try SyncReplica(store: store).merge([record])
        XCTAssertEqual(reloads.count, 2, "iCloud can send the same record again")
    }

    func testAnUnchangedStartFreshDayReloadsNothing() throws {
        let (store, reloads) = try refreshedStore()
        let marker = StartFresh.marker(from: try today, at: t0)
        try store.update(.syncedMarkers) { $0.startFresh = marker }
        XCTAssertEqual(reloads.count, 2)
        try store.update(.syncedMarkers) { $0.startFresh = marker }
        XCTAssertEqual(reloads.count, 2)
        try store.update(.syncedMarkers) {
            $0.startFresh = StartFresh.marker(from: try self.today, at: self.t0.addingTimeInterval(60))
        }
        XCTAssertEqual(reloads.count, 2, "the same day, saved again later")
        try store.update(.syncedMarkers) { $0.dismissedMessages["welcome"] = self.t0 }
        XCTAssertEqual(reloads.count, 2, "another marker, with a fresh start set")
    }

    func testInstallingTwiceReloadsOnce() throws {
        let (store, reloads) = try refreshedStore()
        WidgetRefresh.install(on: store, now: { [t0] in t0 }, timeZone: { .current }, reload: { reloads.add() })
        try store.update(.settings) { $0.goal = Stamped(4, changedAt: self.t0) }
        XCTAssertEqual(reloads.count, 2)
    }
}
