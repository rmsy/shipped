// StoreSourceTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The live data source over a shared store in a temporary folder.
@MainActor
final class StoreSourceTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private let suite = "StoreSourceTests"
    private let t0 = Date(timeIntervalSince1970: 1_797_350_531)

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StoreSourceTests-\(UUID().uuidString)", isDirectory: true)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        defaults.removePersistentDomain(forName: suite)
        try super.tearDownWithError()
    }

    private func makeSource() throws -> (StoreSource, SharedStore) {
        let store = try SharedStore.open(directory: directory)
        return (StoreSource(defaults: defaults, open: { store }, reportState: { _ in }), store)
    }

    func testLoadsWhatTheStoreHolds() throws {
        let (source, store) = try makeSource()
        let day = try XCTUnwrap(DayKey(rawValue: "2026-12-15"))
        let commit = CommitRecord(id: try XCTUnwrap(CommitID(rawValue: "3f9a1c07be42")), repo: "rmsy/shipped",
                                  branch: "main", defaultBranch: "main", accounts: [406_387], receivedAt: t0)
        try store.write { transaction in
            try transaction.update(.settings) { $0.goal = Stamped(3, changedAt: self.t0) }
            try transaction.update(.day(day)) { $0.commits = [commit] }
            try transaction.update(.repoCatalog) {
                $0.repos = [RepoCatalog.Repo(fullName: "rmsy/shipped", isPrivate: false)]
            }
        }

        let snapshot = try source.load()
        XCTAssertEqual(snapshot.settings.goal.value, 3)
        XCTAssertEqual(snapshot.days.map(\.day), [day])
        XCTAssertEqual(snapshot.repoCatalog.repos.map(\.fullName), ["rmsy/shipped"])
        XCTAssertEqual(snapshot.device?.deviceID, try store.read(.deviceSetup).deviceID)
        XCTAssertFalse(snapshot.setupFinished)
    }

    func testSavesEachChangeToTheStore() throws {
        let (source, store) = try makeSource()
        var settings = UserSettings.initial
        settings.goal = Stamped(4, changedAt: t0)
        try source.save(.settings(settings))
        var device = try store.read(.deviceSetup)
        device.screenTimeAllowed = true
        try source.save(.device(device))
        let pass = PassUse(week: try XCTUnwrap(DayKey(rawValue: "2026-12-14")), startedAt: t0,
                           endsAt: t0.addingTimeInterval(3600))
        try source.save(.passUse(pass))
        try source.save(.passUse(pass))
        try source.save(.setupFinished)

        XCTAssertEqual(try store.read(.settings).goal.value, 4)
        XCTAssertTrue(try store.read(.deviceSetup).screenTimeAllowed)
        XCTAssertEqual(try store.read(.passUses), [pass])
        XCTAssertTrue(try source.load().setupFinished)
    }

    func testKeepsTheFirstTimeTheRecapWasSeen() throws {
        let (source, store) = try makeSource()
        let day = try XCTUnwrap(DayKey(rawValue: "2026-12-15"))
        let commit = CommitRecord(id: try XCTUnwrap(CommitID(rawValue: "3f9a1c07be42")), repo: "rmsy/shipped",
                                  branch: "main", defaultBranch: "main", accounts: [406_387], receivedAt: t0)
        try store.update(.day(day)) { $0.commits = [commit] }

        try source.save(.recapSeen(day, at: t0.addingTimeInterval(60)))
        try source.save(.recapSeen(day, at: t0.addingTimeInterval(120)))
        XCTAssertEqual(try store.read(.day(day)).recapSeenAt, t0.addingTimeInterval(60))
        try source.save(.recapSeen(day, at: t0.addingTimeInterval(30)))
        XCTAssertEqual(try store.read(.day(day)).recapSeenAt, t0.addingTimeInterval(30))
        XCTAssertEqual(try store.read(.day(day)).commits, [commit])

        let other = try XCTUnwrap(DayKey(rawValue: "2026-12-16"))
        try source.save(.recapSeen(other, at: t0))
        XCTAssertEqual(try store.read(.day(other)).recapSeenAt, t0)
    }

    func testASaveDoesNotUndoAChangeMadeSinceTheLoad() throws {
        let (source, store) = try makeSource()
        let snapshot = try source.load()
        // The push token arrives after the screen's copy was read.
        try store.update(.deviceSetup) { $0.pushToken = "ab" }
        var device = try XCTUnwrap(snapshot.device)
        device.screenTimeAllowed = true
        XCTAssertThrowsError(try source.save(.device(device))) { error in
            XCTAssertTrue(error is StoreSource.ChangedElsewhere)
        }
        XCTAssertEqual(try store.read(.deviceSetup).pushToken, "ab")

        // Read again, the change saves.
        var fresh = try XCTUnwrap(try source.load().device)
        fresh.screenTimeAllowed = true
        try source.save(.device(fresh))
        XCTAssertEqual(try store.read(.deviceSetup), fresh)
    }

    func testTheModelTriesARefusedDeviceSaveAgainOnAFreshCopy() throws {
        let (source, store) = try makeSource()
        let model = AppModel(source: source)
        // The push token arrives after the model read the setup.
        try store.update(.deviceSetup) { $0.pushToken = "ab" }
        try model.changeDevice { $0.screenTimeAllowed = true }

        let saved = try store.read(.deviceSetup)
        XCTAssertTrue(saved.screenTimeAllowed)
        XCTAssertEqual(saved.pushToken, "ab")
        XCTAssertEqual(model.device, saved)
    }

    func testASettingsSaveKeepsAChangeMadeSinceTheLoad() throws {
        let (source, store) = try makeSource()
        let snapshot = try source.load()
        // Another device's day end arrives through iCloud after the screen
        // read the settings.
        let sevenAM = try XCTUnwrap(DayEnd(minutesAfterMidnight: 7 * 60))
        try store.update(.settings) { $0.dayEnd = Stamped(sevenAM, changedAt: self.t0) }

        var settings = snapshot.settings
        settings.goal = Stamped(3, changedAt: t0.addingTimeInterval(60))
        try source.save(.settings(settings))

        let saved = try store.read(.settings)
        XCTAssertEqual(saved.goal, Stamped(3, changedAt: t0.addingTimeInterval(60)))
        XCTAssertEqual(saved.dayEnd, Stamped(sevenAM, changedAt: t0))
    }

    func testTheLatestChangeOfOneSettingWins() throws {
        let (source, store) = try makeSource()
        let snapshot = try source.load()
        try store.update(.settings) { $0.goal = Stamped(2, changedAt: self.t0) }

        // The screen's change is the later one.
        var later = snapshot.settings
        later.goal = Stamped(4, changedAt: t0.addingTimeInterval(60))
        try source.save(.settings(later))
        XCTAssertEqual(try store.read(.settings).goal.value, 4)

        // A copy changed before what is stored now doesn't undo it.
        var earlier = snapshot.settings
        earlier.goal = Stamped(5, changedAt: t0.addingTimeInterval(30))
        try source.save(.settings(earlier))
        XCTAssertEqual(try store.read(.settings).goal, Stamped(4, changedAt: t0.addingTimeInterval(60)))
    }

    func testASyncedMarkersSaveKeepsAChangeMadeSinceTheLoad() throws {
        let (source, store) = try makeSource()
        let snapshot = try source.load()
        try store.update(.syncedMarkers) { $0.dismissedMessages["outage"] = self.t0 }

        var markers = snapshot.syncedMarkers
        let lastDay = try XCTUnwrap(DayKey(rawValue: "2026-12-14"))
        markers.streakEndedSeen = Stamped(lastDay, changedAt: t0.addingTimeInterval(60))
        try source.save(.syncedMarkers(markers))

        let saved = try store.read(.syncedMarkers)
        XCTAssertEqual(saved.streakEndedSeen.value, lastDay)
        XCTAssertEqual(saved.dismissedMessages, ["outage": t0])
    }

    func testADayFromANewerVersionIsLeftOut() throws {
        let (source, store) = try makeSource()
        let today = try XCTUnwrap(DayKey(rawValue: "2026-12-15"))
        let commit = CommitRecord(id: try XCTUnwrap(CommitID(rawValue: "3f9a1c07be42")), repo: "rmsy/shipped",
                                  branch: "main", defaultBranch: "main", accounts: [406_387], receivedAt: t0)
        try store.update(.day(today)) { $0.commits = [commit] }
        let newer = directory.appendingPathComponent("synced/days/2026-12-14.json")
        try Data(#"{"format":99,"value":{}}"#.utf8).write(to: newer)
        try store.update(.settings) { $0.goal = Stamped(2, changedAt: self.t0) }

        let snapshot = try source.load()
        XCTAssertEqual(snapshot.settings.goal.value, 2)
        XCTAssertEqual(snapshot.days.map(\.day), [today])
    }

    func testARepoListFromANewerVersionLoadsAsEmpty() throws {
        let (source, store) = try makeSource()
        try store.update(.settings) { $0.goal = Stamped(2, changedAt: self.t0) }
        let newer = directory.appendingPathComponent("synced/repo-catalog.json")
        try Data(#"{"format":99,"value":{}}"#.utf8).write(to: newer)

        let snapshot = try source.load()
        XCTAssertEqual(snapshot.settings.goal.value, 2)
        XCTAssertEqual(snapshot.repoCatalog, RepoCatalog())
    }

    func testTellsTheWorkerAfterASettingsChangeOnly() async throws {
        let store = try SharedStore.open(directory: directory)
        let reported = expectation(description: "reported the state")
        let source = StoreSource(defaults: defaults, open: { store }, reportState: { reportedStore in
            XCTAssertTrue(reportedStore === store)
            reported.fulfill()
        })
        let snapshot = try source.load()
        var device = try XCTUnwrap(snapshot.device)
        device.screenTimeAllowed = true
        try source.save(.device(device))
        try source.save(.setupFinished)

        var settings = snapshot.settings
        settings.goal = Stamped(5, changedAt: t0)
        try source.save(.settings(settings))
        await fulfillment(of: [reported], timeout: 5)
    }

    // MARK: Refresh

    /// A source whose iOS answers `screenTimeAllowed` to every read, with
    /// no real waits. `ScreenTimeAccessCheckTests` covers the settle rule.
    private func makeSource(screenTimeAllowed: Bool) throws -> (StoreSource, SharedStore) {
        let store = try SharedStore.open(directory: directory)
        let source = StoreSource(defaults: defaults, open: { store }, reportState: { _ in },
                                 screenTimeAllowed: { screenTimeAllowed }, sleep: { _ in })
        return (source, store)
    }

    func testRefreshSavesScreenTimeTurnedOff() async throws {
        let (source, store) = try makeSource(screenTimeAllowed: false)
        try store.update(.deviceSetup) { $0.screenTimeAllowed = true }
        try source.save(.setupFinished)

        await source.refresh()
        XCTAssertFalse(try store.read(.deviceSetup).screenTimeAllowed)
    }

    func testRefreshSavesScreenTimeTurnedBackOnAndNothingElse() async throws {
        let (source, store) = try makeSource(screenTimeAllowed: true)
        try source.save(.setupFinished)
        try store.update(.deviceSetup) {
            $0.screenTimeAllowed = false
            $0.pushToken = "ab"
        }

        await source.refresh()
        let device = try store.read(.deviceSetup)
        XCTAssertTrue(device.screenTimeAllowed)
        XCTAssertEqual(device.pushToken, "ab")
    }

    func testRefreshLeavesScreenTimeAloneBeforeSetupFinished() async throws {
        let (source, store) = try makeSource(screenTimeAllowed: true)

        await source.refresh()
        XCTAssertFalse(try store.read(.deviceSetup).screenTimeAllowed)
    }

    func testAFailedOpenFailsTheLoad() {
        struct NoGroup: Error {}
        let source = StoreSource(defaults: defaults, open: { throw NoGroup() })
        XCTAssertThrowsError(try source.load())
    }

    func testAnnouncesTheStoresChanges() async throws {
        let (source, store) = try makeSource()
        var changes = source.changes().makeAsyncIterator()
        try store.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0 }
        let changed: Void? = await changes.next()
        XCTAssertNotNil(changed)
    }
}
