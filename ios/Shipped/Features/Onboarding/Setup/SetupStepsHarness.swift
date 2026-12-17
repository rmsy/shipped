// SetupStepsHarness.swift
// Debug builds only: steps 9 to 11 outside the onboarding flow, one after
// the other, then what they saved. UI tests drive it (`-scene onboardingSetup`)
// without walking the steps before, and it shows the steps working away
// from the flow, as the second-device flow (#106) will use them. Debug
// only, so its words aren't localised.
#if DEBUG
import FamilyControls
import SwiftUI
import SharedKit

struct SetupStepsHarness: View {
    @Environment(AppModel.self) private var model
    @State private var step: OnboardingStep? = .screenTime

    var body: some View {
        Group {
            switch step {
            case .screenTime: ScreenTimeStep()
            case .chooseApps: ChooseAppsStep()
            case .notifications: NotificationsStep()
            default: saved
            }
        }
        .id(step)
        .environment(\.onboarding, OnboardingActions { advance() })
        .testMarker("setup.harness.\(step?.rawValue ?? "saved")")
    }

    private func advance() {
        switch step {
        case .screenTime: step = .chooseApps
        case .chooseApps: step = .notifications
        default: step = nil
        }
    }

    /// What the steps saved, one line each, for the tests to read.
    private var saved: some View {
        let device = model.device
        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
                line("screenTime", "Screen Time allowed: \(device?.screenTimeAllowed == true)")
                line("picks", "Picks: \(picks(device?.appSelection))")
                line("notifications", "Notifications: \(model.settings.notifications.value.rawValue)")
                line("notifyOnThisDevice", "Notify on this device: \(device?.notifyOnThisDevice == true)")
                Button { step = .notifications } label: { Text(verbatim: "Back to notifications") }
                    .buttonStyle(.shippedSecondary)
                    .accessibilityIdentifier("setup.harness.backToNotifications")
            }
            .padding(Spacing.screen)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ id: String, _ text: String) -> some View {
        Text(verbatim: text)
            .shippedFont(.rowValue)
            .foregroundStyle(.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("setup.saved.\(id)")
    }

    /// "none" before the picker, "nothing" for an empty pick, else
    /// "picked" (the fake picker's picks can't be read as a selection).
    private func picks(_ data: Data?) -> String {
        guard let data else { return "none" }
        guard let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return "picked"
        }
        return AppPicks.isEmpty(selection) ? "nothing" : "picked"
    }
}
#endif
