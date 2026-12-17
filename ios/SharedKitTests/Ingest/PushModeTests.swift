// PushModeTests.swift
import XCTest
@testable import SharedKit

/// The push mode the device state call carries, for every combination of
/// the notification style, this device's switch and iOS's permission
/// (#120): the style only when the switch is on and iOS allows it,
/// otherwise silent (`never`).
final class PushModeTests: IngestTestCase {
    func testThePushModeForEachStyleSwitchAndPermission() throws {
        let now = try Counting.time("2026-12-16T15:00:00Z")
        for choice in NotificationChoice.allCases {
            for notifiesHere in [true, false] {
                for allowed in [true, false] {
                    try store.update(.settings) { $0.notifications = Counting.stamped(choice) }
                    try store.update(.deviceSetup) { $0.notifyOnThisDevice = notifiesHere }
                    let state = try DeviceStateReport.current(store: store, now: now, timeZone: chicago,
                                                              notificationsAllowed: allowed)
                    let expected: PushMode = notifiesHere && allowed ? PushMode(choice) : .never
                    XCTAssertEqual(state.pushMode, expected, "\(choice), switch \(notifiesHere), allowed \(allowed)")
                }
            }
        }
    }

    func testTheSwitchOffIsSilentWhateverTheStyle() throws {
        let now = try Counting.time("2026-12-16T15:00:00Z")
        try store.update(.deviceSetup) { $0.notifyOnThisDevice = false }
        for choice in NotificationChoice.allCases {
            try store.update(.settings) { $0.notifications = Counting.stamped(choice) }
            let state = try DeviceStateReport.current(store: store, now: now, timeZone: chicago, notificationsAllowed: true)
            XCTAssertEqual(state.pushMode, .never, "\(choice)")
        }
    }

    func testEachStyleMapsToItsOwnMode() {
        XCTAssertEqual(PushMode(.everyCommit), .everyCommit)
        XCTAssertEqual(PushMode(.bigMoments), .bigMoments)
        XCTAssertEqual(PushMode(.never), .never)
    }
}
