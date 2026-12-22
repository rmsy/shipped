// SceneSet+Filters.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let filters = SceneSet(scenes: [
        SceneEntry("whatCounts", ticket: 119, fixtures: [.twoAccounts]) { WhatCountsScreen() },
    ])
}
#endif
