// GoalStepsHarness.swift
// Debug builds only: steps 5 to 8 outside the onboarding flow, one after
// the other, then what they saved. UI tests drive it
// (`-scene onboardingGoalSteps`) without walking the practice before.
// Connecting first answers each way it can fail, then connects. Debug
// only, so its words aren't localised.
#if DEBUG
import SwiftUI
import SharedKit

struct GoalStepsHarness: View {
    @Environment(AppModel.self) private var model
    @State private var accounts: FakeGitHubAccounts?
    private let steps: [OnboardingStep] = [.connectGitHub, .dailyGoal, .promise, .countingDays]
    /// The step on screen; past the last, what they saved.
    @State private var index = 0

    var body: some View {
        let step = steps.indices.contains(index) ? steps[index] : nil
        VStack(spacing: 0) {
            // Which page is showing, for the tests. A line of text, as in
            // `SetupStepsHarness`.
            Text(verbatim: "Goal harness: \(step?.rawValue ?? "saved")")
                .shippedFont(.footnote)
                .foregroundStyle(.textSecondary)
                .accessibilityIdentifier("goal.harness.\(step?.rawValue ?? "saved")")
            if let step, let accounts {
                OnboardingStepHost(step)
                    .id(step)
                    .environment(\.onboarding, OnboardingActions { index += 1 })
                    .environment(\.gitHubAccounts, accounts)
            } else {
                saved
            }
        }
        .onAppear {
            accounts = accounts ?? FakeGitHubAccounts(
                model: model, failingFirst: [.cancelled, .appNotInstalled, .failed(.offline)])
        }
    }

    /// What the steps saved, one line each, for the tests to read.
    private var saved: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            line("accounts", model.accounts.map(\.login).joined(separator: ", "))
            line("goal", "\(model.goal)")
            line("days", model.settings.countingDays.value.days.sorted().map(\.rawValue).joined(separator: ", "))
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func line(_ id: String, _ text: String) -> some View {
        Text(verbatim: text)
            .shippedFont(.rowValue)
            .foregroundStyle(.textPrimary)
            .accessibilityIdentifier("goal.saved.\(id)")
    }
}
#endif
