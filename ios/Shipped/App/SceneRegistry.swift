// SceneRegistry.swift
// Debug builds only. Every screen the scene launcher can open alone, with
// the fixtures it is tested on: SceneRenderTests renders each scene on each
// of its fixtures. A screen ticket adds or changes its
// own lines here; that is not an overlap with another ticket.
#if DEBUG
import SwiftUI

enum SceneRegistry {
    @MainActor static let all: [SceneEntry] = [
        // Set up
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
        SceneEntry("onboardingConnectGitHub", ticket: 110, fixtures: [.notSetUp], inNavigationStack: false) {
            OnboardingStepHost(.connectGitHub)
        },
        SceneEntry("onboardingConnectFailed", ticket: 110, fixtures: [.notSetUp], inNavigationStack: false) {
            OnboardingStepHost(.connectGitHub) {
                ConnectGitHubStep(failure: ConnectFailureText.failed(.offline, login: nil))
            }
        },
        SceneEntry("onboardingDailyGoal", ticket: 110, fixtures: [.notSetUp], inNavigationStack: false) {
            OnboardingStepHost(.dailyGoal)
        },
        SceneEntry("onboardingDailyGoalNoHistory", ticket: 110, fixtures: [.notSetUp], inNavigationStack: false) {
            OnboardingStepHost(.dailyGoal).environment(\.goalHistory, GoalHistory { nil })
        },
        SceneEntry("onboardingPromise", ticket: 110, fixtures: [.threeOfFive], inNavigationStack: false) {
            OnboardingStepHost(.promise)
        },
        SceneEntry("onboardingPromiseSigned", ticket: 110, fixtures: [.threeOfFive], inNavigationStack: false) {
            OnboardingStepHost(.promise) { PromiseStep(signature: .sample) }
        },
        SceneEntry("onboardingDays", ticket: 110, fixtures: [.notSetUp], inNavigationStack: false) {
            OnboardingStepHost(.countingDays)
        },
        SceneEntry("onboardingGoalSteps", ticket: 110, fixtures: [.notSetUp], inNavigationStack: false) {
            GoalStepsHarness()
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
        SceneEntry("secondDevice", ticket: 106, fixtures: [.secondDevice], inNavigationStack: false) {
            SecondDeviceFlow()
        },
        SceneEntry("secondDeviceFinish", ticket: 106, fixtures: [.secondDevice], inNavigationStack: false) {
            SecondDeviceFlow.afterWelcome()
        },
        SceneEntry("secondDeviceOtherICloud", ticket: 106, fixtures: [.secondDevice], inNavigationStack: false) {
            SecondDeviceFlow().iCloudStatus(.differentAccount)
        },
        SceneEntry("iCloudWait", ticket: 106, fixtures: [.notSetUp], inNavigationStack: false) {
            ICloudWaitScene(answer: .dataAfter(.seconds(3)))
        },
        SceneEntry("iCloudWaitNothing", ticket: 106, fixtures: [.notSetUp], inNavigationStack: false) {
            ICloudWaitScene(answer: .never)
        },
        SceneEntry("paywall", ticket: 52, fixtures: [.notSetUp, .subscriptionEnded, .firstDay]) { PaywallScreen() },
        SceneEntry("trialReminder", ticket: 52, fixtures: [.notSetUp]) { TrialReminderScene() },

        // Every day
        SceneEntry("today", ticket: 112, fixtures: [
            .firstDay, .threeOfFive, .goalMet, .sevenOfFive, .dayOff, .streakEnded, .passRunning,
            .appsUnreadable, .registrationFailing, .paymentProblem, .commitsDidntCount,
        ]) { TodayScreen() },
        SceneEntry("recap", ticket: 113, fixtures: [
            .goalMet, .goalMetOneCommit, .goalMetThirty, .goalMetFirstDay, .goalMetSeen,
        ]) { RecapScreen() },
        SceneEntry("afterTheGoal", ticket: 113, fixtures: [.goalMet, .goalMetThirty]) { AfterTheGoalScreen() },
        SceneEntry("share", ticket: 114, fixtures: [.goalMet, .twoAccounts, .firstDay, .dayOff, .subscriptionEnded]) {
            ShareScreen(subject: .streak)
        },
        SceneEntry("cards", ticket: 122, fixtures: [.commitsDidntCount]) { TodayCards() },
        SceneEntry("motivation", ticket: 125, fixtures: [.firstDay, .threeOfFive, .goalMet, .sevenOfFive]) {
            MotivationScene()
        },

        // History and You
        SceneEntry("history", ticket: 115, fixtures: [
            .yearOfHistory, .threeOfFive, .threeDays, .firstDay, .dayOff, .subscriptionEnded,
        ]) { HistoryScreen() },
        SceneEntry("you", ticket: 116, fixtures: [.yearOfHistory, .threeOfFive, .firstDay, .streakEnded]) {
            YouScreen()
        },

        // Settings and its pages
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
        SceneEntry("whatCounts", ticket: 119, fixtures: [.twoAccounts]) { WhatCountsScreen() },
        SceneEntry("notifications", ticket: 120, fixtures: [.threeOfFive]) { NotificationSettingsScreen() },
        SceneEntry("notificationsNotAsked", ticket: 120, fixtures: [.threeOfFive]) {
            NotificationSettingsScreen().environment(\.notificationSystem, FakeNotificationSystem.starting(.notAsked))
        },
        SceneEntry("notificationsOff", ticket: 120, fixtures: [.threeOfFive]) {
            NotificationSettingsScreen().environment(\.notificationSystem, FakeNotificationSystem.starting(.denied))
        },
        SceneEntry("accounts", ticket: 104, fixtures: [.twoAccounts, .accountToReconnect, .reconnectGitHub]) {
            AccountsScreen()
        },
        SceneEntry("accountsReauthorize", ticket: 104, fixtures: [.twoAccounts]) { AccountsScene(.reauthorize) },
        SceneEntry("accountsConnectFails", ticket: 104, fixtures: [.twoAccounts]) { AccountsScene(.connectFails) },
        SceneEntry("accountsRemoveFails", ticket: 104, fixtures: [.twoAccounts]) { AccountsScene(.removeFails) },
        SceneEntry("accountAdded", ticket: 104, fixtures: [.twoAccounts], inNavigationStack: false) {
            AccountAddedScreen(login: "mona-oss", linked: 3) {}
        },
        SceneEntry("emergencyPass", ticket: 101, fixtures: [.threeOfFive, .passRunning, .passUsed]) {
            EmergencyPassScreen()
        },
        SceneEntry("subscription", ticket: 124, fixtures: [.threeOfFive, .paymentProblem, .lifetime, .subscriptionEnded]) {
            SubscriptionScreen()
        },
        // Mail is off in Help's scenes, so "Send feedback" opens the copy
        // page on every simulator.
        SceneEntry("help", ticket: 67, fixtures: [.threeOfFive]) {
            HelpScreen(canSendMail: { false })
        },
        SceneEntry("helpTranslation", ticket: 67, fixtures: [.threeOfFive]) {
            HelpScreen(canSendMail: { false }, context: .german)
        },
        SceneEntry("helpCopy", ticket: 67, fixtures: [.threeOfFive, .twoAccounts]) { HelpCopyScene() },

        // When something is off
        SceneEntry("subscriptionEnded", ticket: 124, fixtures: [.subscriptionEnded, .billingRetry],
                   inNavigationStack: false) { SubscriptionEndedScreen() },
        SceneEntry("reconnectGitHub", ticket: 123, fixtures: [.reconnectGitHub]) {
            ProblemScreen(problem: .reconnectGitHub)
        },
        SceneEntry("gitHubNotConnected", ticket: 123, fixtures: [.gitHubNotConnected]) {
            ProblemScreen(problem: .gitHubNotConnected)
        },
        SceneEntry("screenTimeOff", ticket: 123, fixtures: [.screenTimeOff]) {
            ProblemScreen(problem: .screenTimeOff)
        },

        // Tools
        SceneEntry("designSystem", ticket: 87, fixtures: [.threeOfFive]) { DesignSystemGallery() },
        SceneEntry("dotField", ticket: 107, fixtures: [.threeOfFive], inNavigationStack: false) { DotFieldGallery() },
        // Broken on purpose: a button with no label, so the accessibility
        // audit's own test sees the audit fail. Exempt in AuditExemptions.
        SceneEntry("auditSelfTest", ticket: 193, fixtures: [.threeOfFive]) {
            Button {} label: { Rectangle().fill(.textPrimary).frame(width: 44, height: 44) }
                .accessibilityIdentifier("audit.unlabelled")
        },
    ]

    @MainActor static func entry(named name: String) -> SceneEntry? {
        all.first { $0.name == name }
    }

    /// Every scene and fixture pair, as "scene/fixture".
    @MainActor static var manifest: [String] {
        all.flatMap { entry in entry.fixtures.map { "\(entry.name)/\($0.rawValue)" } }
    }
}

/// One screen the launcher can open.
struct SceneEntry: Identifiable {
    let name: String
    /// The ticket that builds the screen.
    let ticket: Int
    /// The fixtures it is rendered on in tests; the first is the default.
    let fixtures: [Fixture]
    /// Whether it opens as the root of a navigation stack, as a tab or a
    /// pushed screen does. A flow with a stack of its own doesn't.
    let inNavigationStack: Bool
    let make: @MainActor () -> AnyView

    var id: String { name }

    init<Content: View>(_ name: String, ticket: Int, fixtures: [Fixture], inNavigationStack: Bool = true,
                        @ViewBuilder _ make: @escaping @MainActor () -> Content) {
        self.name = name
        self.ticket = ticket
        self.fixtures = fixtures
        self.inNavigationStack = inNavigationStack
        self.make = { AnyView(make()) }
    }
}
#endif
