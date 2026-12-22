// ICloudNoteTests.swift
import Observation
import XCTest
import SharedKit
@testable import Shipped

/// The note Settings shows for iCloud sync's status, and the model's
/// following of that status.
@MainActor
final class ICloudNoteTests: XCTestCase {

    func testSignedOutAndRestrictedReadOff() {
        XCTAssertEqual(ICloudNote(.signedOut), .off)
        XCTAssertEqual(ICloudNote(.restricted), .off)
    }

    func testFullDeletedAndAnotherAccountHaveTheirOwnNotes() {
        XCTAssertEqual(ICloudNote(.full), .full)
        XCTAssertEqual(ICloudNote(.deletedInICloud), .paused)
        XCTAssertEqual(ICloudNote(.differentAccount), .switchedAccount)
    }

    func testSyncingCheckingOrAnOutageShowNothing() {
        XCTAssertNil(ICloudNote(.on))
        XCTAssertNil(ICloudNote(.starting))
        XCTAssertNil(ICloudNote(.unavailable))
    }

    func testTheModelFollowsTheStatus() async {
        let model = AppModel(source: FakeStore(.threeOfFive), iCloud: .fixed(.deletedInICloud))
        XCTAssertEqual(model.iCloudStatus, .deletedInICloud)

        let changed = expectation(description: "The status changed")
        withObservationTracking {
            _ = model.iCloudStatus
        } onChange: {
            changed.fulfill()
        }
        await model.resumeICloudSync()
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertEqual(model.iCloudStatus, .on)
    }

    func testTheSwitchedAccountNoteGoesOnceMerged() async {
        let model = AppModel(source: FakeStore(.threeOfFive), iCloud: .fixed(.differentAccount))
        XCTAssertEqual(ICloudNote(model.iCloudStatus), .switchedAccount)
        await model.mergeICloudAccounts()
        XCTAssertNil(ICloudNote(model.iCloudStatus))
    }

    func testSwappingICloudSyncRedrawsWhatReadsIt() async {
        let model = AppModel(source: FakeStore(.threeOfFive), iCloud: .fixed(.starting))
        let changed = expectation(description: "The status changed")
        withObservationTracking {
            _ = model.iCloudStatus
        } onChange: {
            changed.fulfill()
        }
        model.iCloud = .fixed(.full)
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertEqual(model.iCloudStatus, .full)
    }
}
