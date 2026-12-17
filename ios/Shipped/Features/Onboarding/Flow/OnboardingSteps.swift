// OnboardingSteps.swift
// The one list of the steps' views. A step ticket replaces its placeholder
// line here with its own view; that is registering the step, not an
// overlap with this flow.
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
        case .connectGitHub, .dailyGoal, .promise, .countingDays:
            OnboardingPlaceholderStep(step: self, ticket: 110)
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

/// A step not built yet: its name from the prototype, the ticket that
/// builds it, and Continue, so the flow can be walked from end to end.
struct OnboardingPlaceholderStep: View {
    let step: OnboardingStep
    let ticket: Int

    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
                title
                    .shippedFont(.headline)
                    .foregroundStyle(surface.primaryText)
                    .accessibilityAddTraits(.isHeader)
                Text("Built in #\(ticket)", tableName: "App",
                     comment: "On a screen not built yet: the GitHub issue that builds it, as '#112'.")
                    .shippedFont(.detail)
                    .foregroundStyle(surface.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(Spacing.screen)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button { onboarding.finish() } label: {
                Text("Continue", tableName: "OnboardingFlow",
                     comment: "Onboarding: the button on a step not built yet, which goes to the next step.")
            }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("onboarding.continue")
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.m)
        }
    }

    /// The step's name, from the prototype's frames. Placeholder copy, gone
    /// when the step's ticket builds it.
    private var title: Text {
        switch step {
        case .distractions:
            return Text("What’s distracting you?", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 1's name, until #109 builds it.")
        case .practiceLocked:
            return Text("Practice: locked", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 2's name, until #109 builds it.")
        case .practiceUnlocked:
            return Text("Practice: unlocked", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 3's name, until #109 builds it.")
        case .practiceDayTwo:
            return Text("Practice: day two", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 4's name, until #109 builds it.")
        case .connectGitHub:
            return Text("Connect GitHub", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 5's name, until #110 builds it.")
        case .dailyGoal:
            return Text("Daily goal", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 6's name, until #110 builds it.")
        case .promise:
            return Text("Your promise", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 7's name, until #110 builds it.")
        case .countingDays:
            return Text("Which days count?", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 8's name, until #110 builds it.")
        case .screenTime:
            return Text("Screen Time", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 9's name, until #111 builds it.")
        case .chooseApps:
            return Text("Choose apps", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 10's name, until #111 builds it.")
        case .notifications:
            return Text("Notifications", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 11's name, until #111 builds it.")
        case .paywall:
            return Text("Paywall", tableName: "OnboardingFlow",
                        comment: "Onboarding placeholder: step 12's name, until #52 builds it.")
        case .goShip:
            // Never a placeholder: `view` shows Go ship itself.
            return Text(verbatim: step.rawValue)
        }
    }
}
