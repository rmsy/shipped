// SharedStoreTests.swift
import XCTest
@testable import SharedKit

final class SharedStoreTests: StoreTestCase {
    // MARK: Reading and writing

    func testUnwrittenValuesReadAsTheirInitialValue() throws {
        let store = try makeStore()
        XCTAssertEqual(try store.read(.settings), .initial)
        XCTAssertEqual(try store.read(.passUses), [])
        XCTAssertEqual(try store.read(.syncedMarkers), SyncedMarkers())
        XCTAssertEqual(try store.read(.repoCatalog), RepoCatalog())
        XCTAssertEqual(try store.read(.deviceMarkers), DeviceMarkers())
        XCTAssertNil(try store.read(.subscription))
        XCTAssertEqual(try store.read(.day(day())), DayRecord(day: try day()))
        XCTAssertEqual(try store.dayKeys(), [])
    }

    func testEveryValueRoundTrips() throws {
        let store = try makeStore()
        let today = try day()
        var settings = UserSettings.initial
        settings.goal = Stamped(3, changedAt: t0)
        settings.accounts = [LinkedAccount(id: 406_387, login: "rmsy", linkedAt: t0, changedAt: t0)]
        let pass = PassUse(week: try day("2026-12-14"), startedAt: t0, endsAt: t0.addingTimeInterval(3600))
        let subscription = SubscriptionState(status: .trial, expiresAt: t0.addingTimeInterval(86_400), checkedAt: t0)
        var markers = DeviceMarkers()
        markers.lastLock = LockOutcome(reason: .goalNotMet)
        let record = DayRecord(day: today, commits: [try commit(1)], goalMetAt: t0)

        try store.write { transaction in
            try transaction.write(.settings, settings)
            try transaction.write(.passUses, [pass])
            try transaction.write(.subscription, subscription)
            try transaction.write(.deviceMarkers, markers)
            try transaction.write(.day(today), record)
        }

        let reopened = try makeStore()
        XCTAssertEqual(try reopened.read(.settings), settings)
        XCTAssertEqual(try reopened.read(.passUses), [pass])
        XCTAssertEqual(try reopened.read(.subscription), subscription)
        XCTAssertEqual(try reopened.read(.deviceMarkers), markers)
        XCTAssertEqual(try reopened.read(.day(today)), record)
    }

    func testTheDeviceIDIsMadeOnceAndKept() throws {
        let first = try makeStore().read(.deviceSetup)
        XCTAssertEqual(try makeStore().read(.deviceSetup).deviceID, first.deviceID)
        try makeStore().update(.deviceSetup) { $0.pushToken = "ab" }
        XCTAssertEqual(try makeStore().read(.deviceSetup).deviceID, first.deviceID)
    }

    func testATransactionReadsItsOwnWrites() throws {
        let store = try makeStore()
        let goal = try store.write { transaction -> Int in
            try transaction.update(.settings) { $0.goal = Stamped(4, changedAt: self.t0) }
            return try transaction.read(.settings).goal.value
        }
        XCTAssertEqual(goal, 4)
    }

    func testAFailedTransactionSavesNothing() throws {
        struct Stop: Error {}
        let store = try makeStore()
        XCTAssertThrowsError(try store.write { transaction in
            try transaction.update(.settings) { $0.goal = Stamped(4, changedAt: self.t0) }
            throw Stop()
        })
        XCTAssertEqual(try store.read(.settings), .initial)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL(StoreKey<UserSettings>.settings).path))
    }

    func testAReadInsideAWriteReadsThroughIt() throws {
        let store = try makeStore()
        let goal = try store.write { transaction -> Int in
            try transaction.update(.settings) { $0.goal = Stamped(6, changedAt: self.t0) }
            return try store.read(.settings).goal.value
        }
        XCTAssertEqual(goal, 6)
    }

    func testAWriteInsideAWriteIsRefused() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.write { _ in try store.update(.settings) { _ in } }) { error in
            XCTAssertEqual(error as? SharedStoreError, .nestedWrite)
        }
    }

    // MARK: Days

    func testEachDayIsItsOwnFile() throws {
        let store = try makeStore()
        let days = try ["2026-12-13", "2026-12-15", "2026-12-14"].map(day)
        for (index, key) in days.enumerated() {
            try store.update(.day(key)) { $0.commits = [try commit(index)] }
        }
        XCTAssertEqual(try store.dayKeys(), days.sorted())
        for key in days {
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL(.day(key)).path))
        }
        let range = try day("2026-12-14")...day("2026-12-15")
        XCTAssertEqual(try store.days(in: range).map(\.day), [try day("2026-12-14"), try day("2026-12-15")])
    }

    func testCommitsCanBeAddedAndWeightsRaised() throws {
        let store = try makeStore()
        let key = StoreKey.day(try day())
        try store.update(key) { $0.commits = [try commit(1)] }
        try store.update(key) { $0.commits = [try commit(1, weight: 3), try commit(2)] }
        XCTAssertEqual(try store.read(key).commits.map(\.weight), [3, 1])
    }

    func testDroppingACommitIsRefused() throws {
        let store = try makeStore()
        let key = StoreKey.day(try day())
        try store.update(key) { $0.commits = [try commit(1), try commit(2)] }
        let before = try Data(contentsOf: fileURL(key))
        let refused = SharedStoreError.notAddOnly(day: try day(), commit: try commit(2).id)
        XCTAssertThrowsError(try store.update(key) { $0.commits.removeLast() }) { error in
            XCTAssertEqual(error as? SharedStoreError, refused)
        }
        XCTAssertEqual(try Data(contentsOf: fileURL(key)), before)
    }

    func testLoweringAWeightIsRefused() throws {
        let store = try makeStore()
        let key = StoreKey.day(try day())
        try store.update(key) { $0.commits = [try commit(1, weight: 4)] }
        XCTAssertThrowsError(try store.update(key) { $0.commits[0].weight = 2 })
        XCTAssertEqual(try store.read(key).commits.map(\.weight), [4])
    }

    func testARecordForAnotherDayIsRefused() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.write { try $0.write(.day(self.day()), DayRecord(day: try self.day("2026-12-14"))) })
    }

    // MARK: Synced and device data

    func testSyncedAndDeviceValuesLiveApart() throws {
        let synced: [String] = [StoreKey<UserSettings>.settings.path, StoreKey<[PassUse]>.passUses.path,
                                StoreKey<SyncedMarkers>.syncedMarkers.path, StoreKey<RepoCatalog>.repoCatalog.path,
                                StoreKey.day(try day()).path]
        let device: [String] = [StoreKey<DeviceSetup>.deviceSetup.path, StoreKey<DeviceMarkers>.deviceMarkers.path,
                                StoreKey<SubscriptionState?>.subscription.path]
        XCTAssertTrue(synced.allSatisfy { $0.hasPrefix("synced/") })
        XCTAssertTrue(device.allSatisfy { $0.hasPrefix("device/") })
    }

    // MARK: Announcing changes

    func testAWriteIsAnnouncedInThisProcess() throws {
        let store = try makeStore()
        let today = try day()
        let key = StoreKey.day(today)
        let announced = expectChange(from: store) { change in
            change.origin == .thisProcess && change.domains == [.synced]
                && change.mayInclude(key) && !change.mayInclude(StoreKey<UserSettings>.settings)
                && change.days == [today]
        }
        try store.update(key) { $0.commits = [try commit(1)] }
        wait(for: [announced], timeout: 1)
    }

    func testAWriteThatChangesNothingIsNotAnnounced() throws {
        let store = try makeStore()
        let announced = expectChange(from: store)
        announced.isInverted = true
        try store.update(.settings) { _ in }
        try store.update(.passUses) { $0 = [] }
        wait(for: [announced], timeout: 0.2)
    }

    func testAfterWriteHooksRunInTheWritingProcess() throws {
        let store = try makeStore()
        let changes = Locked<[SharedStore.Change]>([])
        store.addAfterWriteHook { change in changes.withLock { $0.append(change) } }
        try store.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0 }
        XCTAssertEqual(changes.withLock { $0.map(\.domains) }, [[.device]])
    }

    #if canImport(Darwin)
    func testAnotherProcessHearsAWrite() throws {
        let listener = try makeStore()
        let writer = try makeStore()
        let heard = expectChange(from: listener) { $0.origin == .otherProcess && $0.domains == [.device] }
        let echoed = expectChange(from: writer) { $0.origin == .otherProcess }
        echoed.isInverted = true
        try writer.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0 }
        wait(for: [heard, echoed], timeout: 2)
    }
    #endif

    // MARK: Files from a newer version, and corrupt files

    func testAFileFromANewerVersionIsLeftUntouchedAndReported() throws {
        let store = try makeStore()
        let url = fileURL(StoreKey<UserSettings>.settings)
        let newer = Data(#"{"format":2,"value":{"shape":"new"}}"#.utf8)
        try newer.write(to: url)

        XCTAssertThrowsError(try store.read(.settings)) { error in
            XCTAssertEqual(error as? SharedStoreError, .newerFormat(file: "synced/settings.json", format: 2))
        }
        XCTAssertThrowsError(try store.update(.settings) { $0.goal = Stamped(2, changedAt: self.t0) })
        XCTAssertThrowsError(try store.write { try $0.write(.settings, .initial) })
        XCTAssertEqual(try Data(contentsOf: url), newer)

        let problems = try store.takeProblems()
        XCTAssertEqual(problems.map(\.kind), [.newerFormat])
        XCTAssertEqual(problems.first?.file, "synced/settings.json")
        XCTAssertEqual(problems.first?.format, 2)

        // Reported once per process, however often it is read.
        XCTAssertThrowsError(try store.read(.settings))
        XCTAssertEqual(try store.takeProblems(), [])
    }

    func testAFailedWriteKeepsTheFreshFileAndTheProblem() throws {
        struct Stop: Error {}
        let store = try makeStore()
        try Data("not json".utf8).write(to: fileURL(StoreKey<DeviceMarkers>.deviceMarkers))
        XCTAssertThrowsError(try store.write { transaction in
            try transaction.update(.deviceMarkers) { $0.lastCatchUpAt = self.t0 }
            throw Stop()
        })
        XCTAssertEqual(try store.read(.deviceMarkers), DeviceMarkers())
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL(StoreKey<DeviceMarkers>.deviceMarkers).path))
        XCTAssertEqual(try store.takeProblems().map(\.kind), [.corrupt])
    }

    func testACorruptFileIsSetAsideAndAFreshOneStarted() throws {
        let store = try makeStore()
        let reported = expectChange(from: store) { $0.mayIncludeProblems }
        let key = StoreKey.day(try day())
        let garbage = Data("{\"format\":1,\"value\":{\"day\":".utf8)
        try garbage.write(to: fileURL(key))

        XCTAssertEqual(try store.read(key), DayRecord(day: try day()))
        try store.update(key) { $0.commits = [try commit(1)] }
        XCTAssertEqual(try store.read(key).commits.count, 1)
        wait(for: [reported], timeout: 1)

        let problems = try store.takeProblems()
        XCTAssertEqual(problems.map(\.kind), [.corrupt])
        let aside = try XCTUnwrap(problems.first?.setAsideAs)
        XCTAssertTrue(aside.hasPrefix("synced/days/2026-12-15.json.corrupt-"))
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(aside)), garbage)
        XCTAssertEqual(try store.dayKeys(), [try day()])
    }

    func testAFileWithNoFormatIsCorrupt() throws {
        let store = try makeStore()
        try Data("[]".utf8).write(to: fileURL(StoreKey<[PassUse]>.passUses))
        XCTAssertEqual(try store.read(.passUses), [])
        XCTAssertEqual(try store.takeProblems().map(\.kind), [.corrupt])
    }

    // MARK: Protection

    #if os(iOS)
    func testFilesAreReadableAfterFirstUnlock() throws {
        let store = try makeStore()
        try store.update(.settings) { $0.goal = Stamped(2, changedAt: self.t0) }
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL(StoreKey<UserSettings>.settings).path)
        // The simulator may not report protection; a device always does.
        if let protection = attributes[.protectionKey] as? FileProtectionType {
            XCTAssertEqual(protection, .completeUntilFirstUserAuthentication)
        }
    }
    #endif
}
