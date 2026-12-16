// OnboardingFlow.swift
import SwiftUI

/// The onboarding flow: its 13 steps, its progress and "Go ship". The app shows it
/// until setup is finished, and it calls `AppModel.finishSetup()` at the end.
///
/// A stub until #108, which builds it to match the design reference.
struct OnboardingFlow: View {
    var body: some View {
        ScreenStub(
            title: Text("Onboarding", tableName: "OnboardingFlow", comment: "Title of the onboarding flow, shown until it is built."),
            ticket: 108
        )
    }
}
