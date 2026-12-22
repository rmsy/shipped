// SceneSet+EmergencyPass.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let emergencyPass = SceneSet(scenes: [
        SceneEntry("emergencyPass", ticket: 101, fixtures: [.threeOfFive, .passRunning, .passUsed]) {
            EmergencyPassScreen()
        },
    ], alsoOn: [
        "today": [.passRunning],
    ])
}
#endif
