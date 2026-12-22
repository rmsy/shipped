// SceneSet+You.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let you = SceneSet(scenes: [
        SceneEntry("you", ticket: 116, fixtures: [.yearOfHistory, .threeOfFive, .firstDay, .streakEnded]) {
            YouScreen()
        },
    ])
}
#endif
