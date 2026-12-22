// SceneSet+SecondDevice.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let secondDevice = SceneSet(scenes: [
        SceneEntry("secondDevice", ticket: 106, fixtures: [.secondDevice], inNavigationStack: false) {
            SecondDeviceFlow()
        },
        SceneEntry("secondDeviceFinish", ticket: 106, fixtures: [.secondDevice], inNavigationStack: false) {
            SecondDeviceFlow.afterWelcome()
        },
        SceneEntry("secondDeviceOtherICloud", ticket: 106, fixtures: [.secondDevice], inNavigationStack: false) {
            SecondDeviceFlow().iCloudStatus(.differentAccount)
        },
        SceneEntry("iCloudWait", ticket: 106, fixtures: [.notSetUp], inNavigationStack: false) {
            ICloudWaitScene(answer: .dataAfter(.seconds(3)))
        },
        SceneEntry("iCloudWaitNothing", ticket: 106, fixtures: [.notSetUp], inNavigationStack: false) {
            ICloudWaitScene(answer: .never)
        },
    ])
}
#endif
