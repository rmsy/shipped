// OnboardingSteps.swift
// The one list of the steps' views.
import SwiftUI

extension OnboardingStep {
    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .distractions:
            DistractionsStep()
        case .practiceLocked:
            PracticeLockedStep()
        case .practiceUnlocked:
            PracticeUnlockedStep()
        case .practiceDayTwo:
            PracticeDayTwoStep()
        case .connectGitHub:
            ConnectGitHubStep()
        case .dailyGoal:
            DailyGoalStep()
        case .promise:
            PromiseStep()
        case .countingDays:
            CountingDaysStep()
        case .screenTime:
            ScreenTimeStep()
        case .chooseApps:
            ChooseAppsStep()
        case .notifications:
            NotificationsStep()
        case .paywall:
            PaywallScreen()
        case .goShip:
            GoShipScreen()
        }
    }
}
