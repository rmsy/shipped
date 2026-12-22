// SceneSet+Today.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let today = SceneSet(scenes: [
        SceneEntry("today", ticket: 112, fixtures: [
            .firstDay, .threeOfFive, .goalMet, .sevenOfFive, .dayOff, .streakEnded,
        ]) { TodayScreen() },
    ])
}
#endif
