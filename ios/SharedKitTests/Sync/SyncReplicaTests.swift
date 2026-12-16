// SyncReplicaTests.swift
import XCTest
@testable import SharedKit

/// The store as sync records: what goes up, and how what comes down merges
/// in. Two stores in two folders stand in for two devices, and the records
/// passed between them for iCloud.
final class SyncReplicaTests: StoreTestCase {
    private typealias C = Counting

    private var otherDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        otherDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SyncReplicaTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        if let otherDirectory { try? FileManager.default.removeItem(at: otherDirectory) }
        try super.tearDownWithError()
    }

    private func devices() throws -> (phone: SyncReplica, pad: SyncReplica) {
        (SyncReplica(store: try makeStore()),
         SyncReplica(store: try SharedStore(directory: otherDirectory, clock: { [t0] in t0 })))
    }

    /// Sends everything `from` holds to `to`, as iCloud would.
    @discardableResult
    private func sync(_ from: SyncReplica, to: SyncReplica) throws -> SyncMergeOutcome {
        try to.merge(from.allRecords())
    }

    // MARK: Records

    func testANewStoreHasNoRecords() throws {
        XCTAssertEqual(try devices().phone.allRecords(), [])
    }

    func testEachValueIsARecordOfItsOwn() throws {
        let phone = try devices().phone
        let changed = try C.time("2026-12-10T00:00:00Z")
        try phone.store.write { transaction in
            try transaction.update(.settings) { settings in
                settings.goal = Stamped(3, changedAt: changed)
                settings.repoSwitches = ["rmsy/shipped": Stamped(false, changedAt: changed)]
                settings.accounts = [try C.account(C.isaac), try C.account(C.work)]
                settings.uncountedEmailsDismissed = ["me@example.com": changed]
            }
            try transaction.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(1)]))
            let use = PassUse(week: try day("2026-12-14"), startedAt: changed, endsAt: changed)
            try transaction.write(.passUses, [use])
            try transaction.update(.syncedMarkers) { markers in
                markers.startFresh = Stamped(try self.day("2026-12-01"), changedAt: changed)
                markers.dismissedMessages = ["welcome": changed]
            }
        }
        let names = Set(try phone.allRecords().map(\.name.rawValue))
        XCTAssertEqual(names, [
            "day.2026-12-15", "setting.goal", "setting.repoSwitches",
            "account.406387", "account.9001", SyncRecordName.dismissal(.email, "me@example.com").rawValue,
            "pass.2026-12-14",
            "marker.startFresh", "dismissal.message.welcome",
        ])
    }

    func testAChangeNamesOnlyTheRecordsItTouched() throws {
        let phone = try devices().phone
        let expectation = expectChange(from: phone.store) { $0.days.count == 1 }
        try phone.store.write { try $0.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(1)])) }
        wait(for: [expectation], timeout: 1)
        let change = SharedStore.Change(origin: .thisProcess, domains: [.synced], days: [try day()],
                                        paths: [StoreKey<DayRecord>.day(try day()).path])
        XCTAssertEqual(try phone.records(for: change).map(\.name), [.day(try day())])
        let deviceOnly = SharedStore.Change(origin: .otherProcess, domains: [.device])
        XCTAssertEqual(try phone.records(for: deviceOnly), [])
    }

    func testARecordCanBeReadByName() throws {
        let phone = try devices().phone
        let long = String(repeating: "x", count: 300)
        try phone.store.update(.syncedMarkers) { $0.dismissedMessages = [long: self.t0] }
        let record = try XCTUnwrap(phone.allRecords().first)
        XCTAssertLessThanOrEqual(record.name.rawValue.count, 255)
        XCTAssertNil(record.name.key, "a shortened name is found by its payload")
        XCTAssertEqual(try phone.record(named: record.name), record)
        XCTAssertNil(try phone.record(named: .day(try day())))
    }

    // MARK: Merging

    func testTwoDevicesEndWithTheSameDay() throws {
        let (phone, pad) = try devices()
        try phone.store.write { try $0.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(1)])) }
        try pad.store.write {
            try $0.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(1, weight: 3), try commit(2)]))
        }
        let toPad = try sync(phone, to: pad)
        XCTAssertEqual(toPad.daysChanged, [], "the pad already has everything the phone has")
        XCTAssertEqual(toPad.toSend, [.day(try day())], "and more, which goes up")
        let toPhone = try sync(pad, to: phone)
        XCTAssertEqual(toPhone.daysChanged, [try day()])
        XCTAssertEqual(try phone.store.read(.day(try day())), try pad.store.read(.day(try day())))
        XCTAssertEqual(try phone.store.read(.day(try day())).commits.map(\.weight), [3, 1])
    }

    func testARecordWithLessThanThisDeviceGoesBackUp() throws {
        let (phone, pad) = try devices()
        try phone.store.write { try $0.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(1)])) }
        try pad.store.write { try $0.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(2)])) }
        let outcome = try sync(phone, to: pad)
        XCTAssertEqual(outcome.toSend, [.day(try day())])
        XCTAssertEqual(outcome.merged[.day(try day())], try pad.record(named: .day(try day())))
    }

    func testSettingsChangedOnTwoDevicesMergeOneByOne() throws {
        let (phone, pad) = try devices()
        try phone.store.update(.settings) { $0.goal = Stamped(4, changedAt: try C.time("2026-12-10T09:00:00Z")) }
        try pad.store.update(.settings) {
            $0.goal = Stamped(2, changedAt: try C.time("2026-12-10T08:00:00Z"))
            $0.branchRule = Stamped(.anyBranch, changedAt: try C.time("2026-12-10T08:00:00Z"))
        }
        let toPad = try sync(phone, to: pad)
        XCTAssertTrue(toPad.settingsChanged)
        try sync(pad, to: phone)
        for device in [phone, pad] {
            let settings = try device.store.read(.settings)
            XCTAssertEqual(settings.goal.value, 4)
            XCTAssertEqual(settings.branchRule.value, .anyBranch)
        }
    }

    func testAnAccountRemovedOnOneDeviceStaysRemovedOnTheOther() throws {
        let (phone, pad) = try devices()
        let removedAt = try C.time("2026-12-10T00:00:00Z")
        try phone.store.update(.settings) { $0.accounts = [try C.account(C.work, removedAt: removedAt)] }
        try pad.store.update(.settings) { $0.accounts = [try C.account(C.work)] }
        try sync(pad, to: phone)
        try sync(phone, to: pad)
        XCTAssertEqual(try pad.store.read(.settings).accounts.first?.removedAt, removedAt)
        XCTAssertEqual(try phone.store.read(.settings).accounts.first?.removedAt, removedAt)
    }

    func testAnAccountMergesInPlaceKeepingTheUsersOrder() throws {
        let (phone, pad) = try devices()
        let accounts = [try C.account(C.work), try C.account(C.isaac)]
        try phone.store.update(.settings) { $0.accounts = accounts }
        try pad.store.update(.settings) { $0.accounts = accounts }
        let outcome = try sync(phone, to: pad)
        XCTAssertFalse(outcome.settingsChanged, "the same accounts change nothing")
        XCTAssertEqual(try pad.store.read(.settings).accounts.map(\.id), [C.work, C.isaac])
    }

    func testPassDismissalsMarkersAndRepoListArrive() throws {
        let (phone, pad) = try devices()
        let use = PassUse(week: try day("2026-12-14"), startedAt: t0, endsAt: t0.addingTimeInterval(3600))
        let catalog = RepoCatalog(repos: [.init(fullName: "rmsy/shipped", isPrivate: false)], updatedAt: t0)
        try phone.store.write { transaction in
            try transaction.write(.passUses, [use])
            try transaction.write(.repoCatalog, catalog)
            try transaction.update(.syncedMarkers) { markers in
                markers.dismissedMessages = ["welcome": self.t0]
                markers.lastReviewPromptAt = self.t0
                markers.streakEndedSeen = Stamped(try self.day("2026-12-09"), changedAt: self.t0)
            }
            try transaction.update(.settings) { $0.uncountedEmailsDismissed = ["me@example.com": self.t0] }
        }
        let outcome = try sync(phone, to: pad)
        XCTAssertTrue(outcome.changedStore)
        XCTAssertTrue(outcome.passUsesChanged)
        XCTAssertEqual(outcome.toSend, [])
        XCTAssertEqual(try pad.store.read(.passUses), [use])
        XCTAssertEqual(try pad.store.read(.repoCatalog), catalog)
        XCTAssertEqual(try pad.store.read(.syncedMarkers), try phone.store.read(.syncedMarkers))
        XCTAssertEqual(try pad.store.read(.settings).uncountedEmailsDismissed, ["me@example.com": t0])
        XCTAssertEqual(try sync(phone, to: pad).changedStore, false, "merging again changes nothing")
    }

    func testARecordFromANewerVersionIsLeftAlone() throws {
        let pad = try devices().pad
        let newer = SyncRecord(name: .day(try day()), format: SyncRecord.format + 1, payload: Data("{}".utf8))
        let outcome = try pad.merge([newer])
        XCTAssertEqual(outcome.newer, [.day(try day())])
        XCTAssertEqual(outcome.toSend, [])
        XCTAssertFalse(outcome.changedStore)
        XCTAssertEqual(try pad.store.dayKeys(), [])
    }

    func testANewerFileHereIsLeftAlone() throws {
        let (phone, pad) = try devices()
        try phone.store.write { try $0.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(1)])) }
        let url = otherDirectory.appendingPathComponent(StoreKey<DayRecord>.day(try day()).path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let newer = Data(#"{"format":2,"value":{"shape":"new"}}"#.utf8)
        try newer.write(to: url)
        let outcome = try sync(phone, to: pad)
        XCTAssertEqual(outcome.newer, [.day(try day())])
        XCTAssertEqual(try Data(contentsOf: url), newer)
        XCTAssertEqual(try pad.allRecords(), [], "a newer file isn't sent")
    }

    func testRecordsThisVersionDoesntKnowAreLeftAlone() throws {
        let pad = try devices().pad
        let unknownSetting = SyncRecord(name: try XCTUnwrap(SyncRecordName(rawValue: "setting.someday")),
                                        payload: Data("{}".utf8))
        let wrongDay = try SyncRecord.make(.day(try day("2026-12-16")), DayRecord(day: try day()))
        let badGoal = try SyncRecord.make(.setting(.goal), Stamped(500, changedAt: t0))
        let outcome = try pad.merge([unknownSetting, wrongDay, badGoal])
        XCTAssertEqual(outcome.unreadable, [unknownSetting.name, wrongDay.name, badGoal.name])
        XCTAssertFalse(outcome.changedStore)
        XCTAssertNil(SyncRecordName(rawValue: "someday.x"), "an unknown kind isn't named")
    }

    func testMergingAddsCommitsToAClosedMissedDayAndLeavesItMissed() throws {
        let (phone, pad) = try devices()
        let missed = DayClose(goal: 1, counted: 0, kind: .counting, closedAt: t0)
        try phone.store.write { try $0.write(.day(try day()), DayRecord(day: try day(), close: missed)) }
        try pad.store.write { try $0.write(.day(try day()), DayRecord(day: try day(), commits: [try commit(1)])) }
        try sync(pad, to: phone)
        let record = try phone.store.read(.day(try day()))
        XCTAssertEqual(record.commits.count, 1)
        XCTAssertEqual(record.close, missed)
    }

    // MARK: iCloud off, then back

    func testChangesMadeWhileOffAreSentWhenSyncRunsAgain() throws {
        let (phone, pad) = try devices()
        var ledger = SyncLedger()
        try phone.store.update(.settings) { $0.goal = Stamped(3, changedAt: self.t0) }
        // Synced once.
        let first = try phone.allRecords()
        XCTAssertEqual(ledger.needsSending(first), [.setting(.goal)])
        try pad.merge(first)
        first.forEach { ledger.noteSynced($0) }
        XCTAssertEqual(ledger.needsSending(try phone.allRecords()), [])
        // iCloud off: the phone keeps working and changing.
        try phone.store.write { transaction in
            try transaction.write(.day(try self.day()), DayRecord(day: try self.day(), commits: [try self.commit(1)]))
            try transaction.update(.settings) { $0.goal = Stamped(5, changedAt: self.t0.addingTimeInterval(60)) }
        }
        // iCloud back: exactly what changed goes up, and the pad gets it.
        let pending = ledger.needsSending(try phone.allRecords())
        XCTAssertEqual(Set(pending), [.setting(.goal), .day(try day())])
        let records = try pending.compactMap { try phone.record(named: $0) }
        try pad.merge(records)
        XCTAssertEqual(try pad.store.read(.settings).goal.value, 5)
        XCTAssertEqual(try pad.store.read(.day(try day())).commits.count, 1)
    }
}
