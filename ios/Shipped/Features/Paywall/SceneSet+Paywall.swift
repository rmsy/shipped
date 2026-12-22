// SceneSet+Paywall.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let paywall = SceneSet(scenes: [
        SceneEntry("paywall", ticket: 52, fixtures: [.notSetUp, .subscriptionEnded, .firstDay]) { PaywallScreen() },
        SceneEntry("trialReminder", ticket: 52, fixtures: [.notSetUp]) { TrialReminderScene() },
    ])
}
#endif
