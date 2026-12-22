// SceneSet+Recap.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let recap = SceneSet(scenes: [
        SceneEntry("recap", ticket: 113, fixtures: [
            .goalMet, .goalMetOneCommit, .goalMetThirty, .goalMetFirstDay, .goalMetSeen,
        ]) { RecapScreen() },
        SceneEntry("afterTheGoal", ticket: 113, fixtures: [.goalMet, .goalMetThirty]) { AfterTheGoalScreen() },
    ])
}
#endif
