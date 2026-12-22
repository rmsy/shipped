// SceneSet+Share.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let share = SceneSet(scenes: [
        SceneEntry("share", ticket: 114, fixtures: [.goalMet, .twoAccounts, .firstDay, .dayOff, .subscriptionEnded]) {
            ShareScreen(subject: .streak)
        },
    ])
}
#endif
