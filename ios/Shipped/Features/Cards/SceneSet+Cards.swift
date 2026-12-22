// SceneSet+Cards.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let cards = SceneSet(scenes: [
        SceneEntry("cards", ticket: 122, fixtures: [.threeOfFive]) { TodayCards() },
    ])
}
#endif
