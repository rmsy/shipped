// SyncRecordTests.swift
import XCTest
@testable import SharedKit

final class SyncRecordTests: XCTestCase {
    func testNamesRoundTrip() throws {
        let day = try XCTUnwrap(DayKey(rawValue: "2026-12-15"))
        let names: [SyncRecordName] = [
            .day(day), .setting(.goal), .account(406_387), .passUse(week: day),
            .dismissal(.email, "me+tag@example.com"), .dismissal(.message, "card.welcome"),
            .marker(.startFresh), .repoCatalog,
        ]
        for name in names {
            let parsed = try XCTUnwrap(SyncRecordName(rawValue: name.rawValue), name.rawValue)
            XCTAssertEqual(parsed, name)
            XCTAssertEqual(parsed.kind, name.kind)
            XCTAssertTrue(name.rawValue.allSatisfy(\.isASCII))
        }
        XCTAssertEqual(SyncRecordName.dismissal(.message, "card.welcome").key, "message.card.welcome")
        let email = SyncRecordName.dismissal(.email, "me+tag@example.com")
        XCTAssertFalse(email.rawValue.contains("example"), "an email isn't spelled out in a record name")
        XCTAssertNotEqual(email, .dismissal(.email, "me@example.com"))
        XCTAssertEqual(SyncRecordName.day(day).rawValue, "day.2026-12-15")
    }

    func testLongAndNonASCIIKeysFitCloudKitsLimit() {
        let long = SyncRecordName.dismissal(.message, String(repeating: "é", count: 200))
        XCTAssertLessThanOrEqual(long.rawValue.count, 255)
        XCTAssertTrue(long.rawValue.allSatisfy(\.isASCII))
        XCTAssertNil(long.key)
        XCTAssertNotEqual(long, .dismissal(.message, String(repeating: "é", count: 201)))
    }

    func testUnknownKindsArentNamed() {
        XCTAssertNil(SyncRecordName(rawValue: "future.thing"))
        XCTAssertNil(SyncRecordName(rawValue: "nodot"))
    }

    func testFingerprintsFollowThePayload() throws {
        let a = try SyncRecord.make(.setting(.goal), Stamped(3, changedAt: Date(timeIntervalSince1970: 1)))
        let b = try SyncRecord.make(.setting(.goal), Stamped(3, changedAt: Date(timeIntervalSince1970: 1)))
        let c = try SyncRecord.make(.setting(.goal), Stamped(4, changedAt: Date(timeIntervalSince1970: 1)))
        XCTAssertEqual(a.fingerprint, b.fingerprint)
        XCTAssertNotEqual(a.fingerprint, c.fingerprint)
        XCTAssertTrue(a.isReadable)
        XCTAssertFalse(SyncRecord(name: a.name, format: SyncRecord.format + 1, payload: a.payload).isReadable)
    }

    func testTheLedgerSendsOnlyWhatChanged() throws {
        let goal3 = try SyncRecord.make(.setting(.goal), Stamped(3, changedAt: Date(timeIntervalSince1970: 1)))
        let goal4 = try SyncRecord.make(.setting(.goal), Stamped(4, changedAt: Date(timeIntervalSince1970: 2)))
        var ledger = SyncLedger()
        XCTAssertEqual(ledger.needsSending([goal3]), [goal3.name])
        ledger.noteSynced(goal3)
        XCTAssertEqual(ledger.needsSending([goal3]), [])
        XCTAssertEqual(ledger.needsSending([goal4]), [goal4.name])
        ledger.forget(goal3.name)
        XCTAssertEqual(ledger.needsSending([goal3]), [goal3.name])
        ledger.noteSynced(goal3)
        ledger.reset()
        XCTAssertEqual(ledger.needsSending([goal3]), [goal3.name])
    }

    // MARK: Accounts

    func testTheFirstAccountAndTheSameAccountSync() {
        XCTAssertEqual(CloudAccount.decide(.available(user: "_a"), lastUser: nil), .sync(user: "_a"))
        XCTAssertEqual(CloudAccount.decide(.available(user: "_a"), lastUser: "_a"), .sync(user: "_a"))
    }

    func testADifferentAccountWaitsForTheUser() {
        XCTAssertEqual(CloudAccount.decide(.available(user: "_b"), lastUser: "_a"), .workAlone(.differentAccount))
    }

    func testICloudOffRestrictedOrUnreachableWorksAlone() {
        XCTAssertEqual(CloudAccount.decide(.noAccount, lastUser: "_a"), .workAlone(.signedOut))
        XCTAssertEqual(CloudAccount.decide(.restricted, lastUser: nil), .workAlone(.restricted))
        XCTAssertEqual(CloudAccount.decide(.temporarilyUnavailable, lastUser: "_a"), .workAlone(.unavailable))
        XCTAssertEqual(CloudAccount.decide(.couldNotDetermine, lastUser: "_a"), .workAlone(.unavailable))
        XCTAssertTrue(CloudSyncStatus.full.isWorkingAlone)
        XCTAssertFalse(CloudSyncStatus.on.isWorkingAlone)
    }
}
