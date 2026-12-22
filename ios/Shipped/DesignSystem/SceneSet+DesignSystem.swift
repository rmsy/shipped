// SceneSet+DesignSystem.swift
// Debug builds only. The design system's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let designSystem = SceneSet(scenes: [
        SceneEntry("designSystem", ticket: 87, fixtures: [.threeOfFive]) { DesignSystemGallery() },
        SceneEntry("dotField", ticket: 107, fixtures: [.threeOfFive], inNavigationStack: false) { DotFieldGallery() },
    ])
}
#endif
