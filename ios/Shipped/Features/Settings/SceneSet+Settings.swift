// SceneSet+Settings.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let settings = SceneSet(scenes: [
        SceneEntry("settings", ticket: 118, fixtures: [.threeOfFive, .twoAccounts, .passRunning, .subscriptionEnded]) {
            SettingsScreen()
        },
        SceneEntry("settingsICloudOff", ticket: 118, fixtures: [.threeOfFive]) {
            SettingsScreen().iCloudStatus(.signedOut)
        },
        SceneEntry("settingsICloudFull", ticket: 118, fixtures: [.threeOfFive]) {
            SettingsScreen().iCloudStatus(.full)
        },
        SceneEntry("settingsICloudPaused", ticket: 270, fixtures: [.threeOfFive]) {
            SettingsScreen().iCloudStatus(.deletedInICloud)
        },
        SceneEntry("settingsGoal", ticket: 118, fixtures: [.threeOfFive, .goalMet]) { SettingsPageScreen(page: .goal) },
        SceneEntry("settingsDays", ticket: 118, fixtures: [.threeOfFive, .dayOff]) { SettingsPageScreen(page: .days) },
        SceneEntry("settingsDayEnd", ticket: 118, fixtures: [.threeOfFive]) { SettingsPageScreen(page: .dayEnd) },
        SceneEntry("settingsLockedApps", ticket: 118, fixtures: [.threeOfFive]) {
            SettingsPageScreen(page: .lockedApps)
        },
    ])
}
#endif
