// SceneSet+History.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let history = SceneSet(scenes: [
        SceneEntry("history", ticket: 115, fixtures: [
            .yearOfHistory, .threeOfFive, .threeDays, .firstDay, .dayOff, .subscriptionEnded,
        ]) { HistoryScreen() },
    ])
}
#endif
