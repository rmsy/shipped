// SceneSet+Notifications.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let notifications = SceneSet(scenes: [
        SceneEntry("notifications", ticket: 120, fixtures: [.threeOfFive]) { NotificationSettingsScreen() },
        SceneEntry("notificationsNotAsked", ticket: 120, fixtures: [.threeOfFive]) {
            NotificationSettingsScreen().environment(\.notificationSystem, FakeNotificationSystem.starting(.notAsked))
        },
        SceneEntry("notificationsOff", ticket: 120, fixtures: [.threeOfFive]) {
            NotificationSettingsScreen().environment(\.notificationSystem, FakeNotificationSystem.starting(.denied))
        },
    ])
}
#endif
