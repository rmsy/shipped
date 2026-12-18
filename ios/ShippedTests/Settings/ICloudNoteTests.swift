// ICloudNoteTests.swift
import Observation
import XCTest
import SharedKit
@testable import Shipped

/// The note Settings shows for iCloud sync's status, and the model's
/// following of that status.
@MainActor
final class ICloudNoteTests: XCTestCase {

    func testEachStatusHasItsNote() {
        for status in CloudSyncStatus.allCases {
            let expected: ICloudNote? = switch status {
            case .signedOut, .restricted: .off
            case .full: .full
            case .deletedInICloud: .paused
            case .starting, .on, .unavailable, .differentAccount: nil
            }
            XCTAssertEqual(ICloudNote(status), expected, "\(status)")
        }
    }

    func testTheModelFollowsTheStatus() {
        let sync = FakeICloud(status: .starting)
        let model = AppModel(source: FakeStore(.threeOfFive), iCloud: sync.link)
        XCTAssertEqual(model.iCloudStatus, .starting)

        var changed = false
        withObservationTracking {
            _ = model.iCloudStatus
        } onChange: {
            changed = true
        }
        sync.status = .signedOut
        XCTAssertTrue(changed)
        XCTAssertEqual(model.iCloudStatus, .signedOut)
    }

    func testResumingAsksICloudSync() async {
        let sync = FakeICloud(status: .deletedInICloud)
        let model = AppModel(source: FakeStore(.threeOfFive), iCloud: sync.link)
        await model.resumeICloudSync()
        XCTAssertEqual(sync.resumes, 1)
    }
}

/// iCloud sync's status as an observable value, as `CloudSyncStatusModel`
/// holds it.
@MainActor
@Observable
private final class FakeICloud {
    var status: CloudSyncStatus
    var resumes = 0

    init(status: CloudSyncStatus) {
        self.status = status
    }

    var link: AppModel.ICloudSync {
        AppModel.ICloudSync(status: { self.status }, resumeAfterDeletion: { self.resumes += 1 })
    }
}
