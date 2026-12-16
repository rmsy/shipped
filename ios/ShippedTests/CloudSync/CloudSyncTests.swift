// CloudSyncTests.swift
import CloudKit
import XCTest
import SharedKit
@testable import Shipped

/// Sync records as CloudKit records, and the state sync keeps between
/// launches. Two real devices on one iCloud account are checked by hand
/// (#131): the simulator can't.
final class CloudSyncTests: XCTestCase {
    private let zone = CloudSync.zoneID
    private let payload = Data(#"{"changedAt":1,"value":3}"#.utf8)

    private func record(_ name: SyncRecordName = .setting(.goal), format: Int = SyncRecord.format) -> SyncRecord {
        SyncRecord(name: name, format: format, payload: payload)
    }

    func testARecordRoundTrips() throws {
        let day = try XCTUnwrap(DayKey(rawValue: "2026-12-15"))
        for name in [SyncRecordName.setting(.goal), .day(day), .dismissal(.email, "me@example.com")] {
            let ckRecord = CloudRecords.ckRecord(record(name), zoneID: zone, systemFields: nil)
            XCTAssertEqual(ckRecord.recordType, name.kind.recordType)
            XCTAssertEqual(ckRecord.recordID, CloudSync.recordID(name))
            XCTAssertEqual(CloudRecords.syncRecord(ckRecord), record(name))
        }
    }

    func testThePayloadIsEncrypted() {
        let ckRecord = CloudRecords.ckRecord(record(), zoneID: zone, systemFields: nil)
        XCTAssertNil(ckRecord[CloudRecords.payloadKey])
        XCTAssertEqual(ckRecord.encryptedValues[CloudRecords.payloadKey] as? Data, payload)
    }

    func testANewerFormatIsReadAsNewer() throws {
        let ckRecord = CloudRecords.ckRecord(record(format: SyncRecord.format + 1), zoneID: zone, systemFields: nil)
        let read = try XCTUnwrap(CloudRecords.syncRecord(ckRecord))
        XCTAssertFalse(read.isReadable)
    }

    func testRecordsThisVersionDoesntKnowAreSkipped() {
        let unknown = CKRecord(recordType: "Future", recordID: CKRecord.ID(recordName: "future.x", zoneID: zone))
        XCTAssertNil(CloudRecords.syncRecord(unknown))
        let wrongType = CKRecord(recordType: "Day", recordID: CloudSync.recordID(.setting(.goal)))
        wrongType[CloudRecords.formatKey] = Int(1)
        wrongType.encryptedValues[CloudRecords.payloadKey] = payload
        XCTAssertNil(CloudRecords.syncRecord(wrongType))
        let noFormat = CKRecord(recordType: "Setting", recordID: CloudSync.recordID(.setting(.goal)))
        noFormat.encryptedValues[CloudRecords.payloadKey] = payload
        XCTAssertNil(CloudRecords.syncRecord(noFormat))
    }

    func testSystemFieldsAreReusedForTheSameRecordOnly() throws {
        let saved = CloudRecords.ckRecord(record(), zoneID: zone, systemFields: nil)
        let fields = CloudRecords.systemFields(saved)
        let restored = try XCTUnwrap(CloudRecords.record(fromSystemFields: fields))
        XCTAssertEqual(restored.recordID, saved.recordID)
        XCTAssertNil(restored.encryptedValues[CloudRecords.payloadKey], "system fields carry no values")

        let again = CloudRecords.ckRecord(record(), zoneID: zone, systemFields: fields)
        XCTAssertEqual(again.recordID, saved.recordID)
        XCTAssertEqual(CloudRecords.syncRecord(again), record())

        // Fields saved for another record are ignored.
        let other = CloudRecords.ckRecord(record(.setting(.dayEnd)), zoneID: zone, systemFields: fields)
        XCTAssertEqual(other.recordID, CloudSync.recordID(.setting(.dayEnd)))
        XCTAssertNil(CloudRecords.ckRecord(record(), zoneID: zone, systemFields: Data("junk".utf8))
            .recordChangeTag)
    }

    func testStateIsKeptBetweenLaunches() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudSyncTests-\(UUID().uuidString)/state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let suite = "CloudSyncTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = CloudSyncStateFile(url: url, defaults: defaults)
        XCTAssertNil(file.load().user, "no file reads as a fresh state")

        var state = CloudSyncState(user: "_abc")
        state.ledger.noteSynced(record())
        state.systemFields["setting.goal"] = Data([1, 2, 3])
        try file.save(state)
        let loaded = file.load()
        XCTAssertEqual(loaded.user, "_abc")
        XCTAssertEqual(loaded.ledger, state.ledger)
        XCTAssertEqual(loaded.systemFields, state.systemFields)
        XCTAssertNil(loaded.engineState)
        XCTAssertFalse(loaded.deletedInICloud)

        try Data("not json".utf8).write(to: url)
        let fresh = file.load()
        XCTAssertEqual(fresh.ledger, SyncLedger(), "an unreadable file reads as a fresh state")
        XCTAssertEqual(fresh.user, "_abc", "for the same account, so another account still waits for the user")
    }

    func testSyncDoesntStartUnderTests() {
        // Starting is a no-op here; it must not touch CloudKit.
        CloudSync.shared.start()
    }
}
