// Fixture+SecondDevice.swift
// Debug builds only. This feature's fixtures, for any screen to use; `Fixture.allCases` gathers the list.
#if DEBUG
import Foundation
import SharedKit

extension Fixture {
    /// Data from iCloud, nothing set up on this device.
    static let secondDevice = Fixture("secondDevice") { $0.secondDevice() }

    static let secondDeviceFixtures: [Fixture] = [
        .secondDevice,
    ]
}

extension FixtureBuilder {
    func secondDevice() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]), connectedBy: Self.otherDevice)
        snapshot.device = DeviceSetup(deviceID: Self.thisDevice)
        snapshot.setupFinished = false
        return snapshot
    }
}
#endif
