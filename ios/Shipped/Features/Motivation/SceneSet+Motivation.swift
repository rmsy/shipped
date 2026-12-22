// SceneSet+Motivation.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let motivation = SceneSet(scenes: [
        SceneEntry("motivation", ticket: 125, fixtures: [.firstDay, .threeOfFive, .goalMet, .sevenOfFive]) {
            MotivationScene()
        },
    ])
}
#endif
