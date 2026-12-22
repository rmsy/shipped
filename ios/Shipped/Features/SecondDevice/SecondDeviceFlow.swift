// SecondDeviceFlow.swift
import SwiftUI
import UIKit

/// Welcome back and finish setup, on a device that finds the user's data in
/// iCloud (boards DeviceWelcome and DeviceFinish). It asks only for what
/// this device needs, Screen Time and the apps to lock, with onboarding's
/// own steps (#111), then calls `AppModel.finishSetup()`; nothing locks on
/// this device before that. It never asks for GitHub, notifications or a
/// subscription. "Start fresh instead" runs onboarding from the goal.
struct SecondDeviceFlow: View {
    /// Where the flow keeps its progress; by default the app's own, or on
    /// fixture data the fixture's.
    var store: SecondDeviceProgressStore?

    @Environment(AppModel.self) private var model

    var body: some View {
        SecondDeviceFlowContent(flow: SecondDeviceFlowModel(app: model, store: store))
    }
}

/// The flow on its model, which tests drive.
struct SecondDeviceFlowContent: View {
    @State private var flow: SecondDeviceFlowModel

    init(flow: @autoclosure () -> SecondDeviceFlowModel) {
        _flow = State(wrappedValue: flow())
    }

    var body: some View {
        let page = flow.page
        content(page)
            .id(page)
            .transition(.opacity)
            .onChange(of: page) {
                // VoiceOver starts again at the top of the new page.
                UIAccessibility.post(notification: .screenChanged, argument: nil)
            }
            // Here rather than on the pages, as the first tap can fail and
            // move on to finish setup at once.
            .announces(failureWords(on: page), trigger: flow.failedSaves)
    }

    /// The failed save's line, on the two pages that show it.
    private func failureWords(on page: SecondDevicePage) -> [String] {
        switch page {
        case .welcome, .finishSetup: return [SaveFailedLine.words]
        case .startedFresh, .otherICloudAccount, .step: return []
        }
    }

    @ViewBuilder private func content(_ page: SecondDevicePage) -> some View {
        switch page {
        case .startedFresh:
            OnboardingFlow()
        case .otherICloudAccount:
            OtherICloudAccountPage(flow: flow)
        case .welcome:
            WelcomeBackPage(flow: flow)
        case .finishSetup:
            FinishSetupPage(flow: flow)
        case .step(let step):
            SecondDeviceStepPage(step: step, flow: flow)
        }
    }
}

/// One of the two steps, as onboarding shows it, with Back to finish setup
/// in place of onboarding's progress.
private struct SecondDeviceStepPage: View {
    let step: SecondDeviceStep
    let flow: SecondDeviceFlowModel

    var body: some View {
        stepView
            .testMarker("secondDevice.step.\(step.rawValue)")
            .environment(\.onboarding, OnboardingActions { [flow, step] in flow.stepFinished(step) })
            .environment(\.onboardingSurface, .canvas)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .top, spacing: 0) { backBar }
            .background { Color.canvas.ignoresSafeArea() }
            .statusBar(on: OnboardingSurface.canvas.statusBarScheme)
            .accessibilityAction(.escape) { flow.back() }
    }

    @ViewBuilder private var stepView: some View {
        switch step {
        case .screenTime: ScreenTimeStep()
        case .chooseApps: ChooseAppsStep()
        }
    }

    private var backBar: some View {
        HStack {
            Button { flow.back() } label: {
                Image(systemName: "chevron.backward")
                    .shippedFont(.emphasis)
                    .frame(width: Size.minimumHitTarget, height: Size.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.textPrimary)
            .accessibilityLabel(Text("Back", tableName: "SecondDevice",
                                     comment: "Second device: the button on a setup step that goes back to Finish setup."))
            .accessibilityIdentifier("secondDevice.back")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.xs)
    }
}
