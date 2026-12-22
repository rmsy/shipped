// SceneSet+Onboarding.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let onboarding = SceneSet(scenes: [
        SceneEntry("onboarding", ticket: 108, fixtures: [.notSetUp], inNavigationStack: false) { OnboardingFlow() },
        SceneEntry("practiceLocked", ticket: 109, fixtures: [.notSetUp], inNavigationStack: false) {
            PracticeScene(.locked)
        },
        SceneEntry("practiceUnlocked", ticket: 109, fixtures: [.notSetUp], inNavigationStack: false) {
            PracticeScene(.unlocked)
        },
        SceneEntry("practiceDayTwo", ticket: 109, fixtures: [.notSetUp], inNavigationStack: false) {
            PracticeScene(.dayTwo)
        },
        SceneEntry("practiceStreak", ticket: 109, fixtures: [.notSetUp], inNavigationStack: false) {
            PracticeScene(.streak)
        },
        SceneEntry("goShip", ticket: 108, fixtures: [.firstDay, .threeOfFive, .goalMet], inNavigationStack: false) {
            OnboardingStepHost(.goShip)
        },
        SceneEntry("onboardingScreenTime", ticket: 111, fixtures: [.notSetUp], inNavigationStack: false) {
            OnboardingStepHost(.screenTime)
        },
        SceneEntry("onboardingChooseApps", ticket: 111, fixtures: [.notSetUp], inNavigationStack: false) {
            OnboardingStepHost(.chooseApps)
        },
        SceneEntry("onboardingNotifications", ticket: 111, fixtures: [.notSetUp, .threeOfFive],
                   inNavigationStack: false) { OnboardingStepHost(.notifications) },
        SceneEntry("onboardingSetup", ticket: 111, fixtures: [.notSetUp], inNavigationStack: false) {
            SetupStepsHarness()
        },
    ])
}
#endif
