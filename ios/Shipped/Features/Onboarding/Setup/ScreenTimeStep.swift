// ScreenTimeStep.swift
import SwiftUI
import SharedKit
import UIKit

/// Step 9, Screen Time: says what is about to be asked, then shows Apple's
/// prompt. Once access is allowed it saves that on this device and the
/// step finishes. Declined, it says so and offers to ask again or to open
/// Settings; it never moves on without access, and it moves on by itself
/// if access was turned on in Settings meanwhile.
///
/// Reusable outside onboarding (#106): it finishes through
/// `\.onboarding`, which a caller can set.
struct ScreenTimeStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingSurface) private var surface
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @State private var declined = false
    @State private var asking = false

    var body: some View {
        let system = model.setupSystem
        SetupPage(
            title: title,
            shape: .symbol(.lock),
            artLabel: Text("Padlock", tableName: "OnboardingSetup",
                           comment: "Screen Time step: VoiceOver's name for the picture of a padlock in dots."),
            info: info
        ) {
            Button { ask(system) } label: {
                declined
                    ? Text("Try again", tableName: "OnboardingSetup",
                           comment: "Screen Time step, after access was declined: shows Apple's prompt again.")
                    : Text("Allow Screen Time access", tableName: "OnboardingSetup",
                           comment: "Screen Time step: the button that shows Apple's Screen Time prompt.")
            }
            .buttonStyle(surface.buttonStyle)
            .disabled(asking)
            .accessibilityIdentifier("onboarding.continue")
            if declined {
                Button { openSettings() } label: {
                    Text("Open Settings", tableName: "OnboardingSetup",
                         comment: "Screen Time step, after access was declined: opens iOS Settings.")
                }
                .buttonStyle(.shippedSecondary)
                .accessibilityIdentifier("setup.openSettings")
            }
        }
        .setupPrompts(system)
        .onChange(of: scenePhase) { _, phase in
            // Back from Settings with access turned on there.
            if phase == .active, declined, system.isScreenTimeAllowed { allowed() }
        }
    }

    private var title: Text {
        if declined {
            return Text("Screen Time access is off.", tableName: "OnboardingSetup",
                        comment: "Screen Time step's headline after Apple's prompt was declined.")
        }
        // Every day counts: the apps lock each morning, not on some days.
        let everyDay = model.settings.countingDays.value.days.count == Weekday.allCases.count
        return everyDay
            ? Text("Lock apps each morning.", tableName: "OnboardingSetup",
                   comment: "Screen Time step's headline when every day of the week counts.")
            : Text("Lock apps on your days.", tableName: "OnboardingSetup",
                   comment: "Screen Time step's headline when only some days count.")
    }

    private var info: Text {
        declined
            ? Text("Allow it to choose the apps that lock.", tableName: "OnboardingSetup",
                   comment: "Screen Time step, after Apple's prompt was declined: what the user can do.")
            : Text("Only the apps you choose will lock.", tableName: "OnboardingSetup",
                   comment: "Screen Time step: the line under the lock.")
    }

    private func ask(_ system: SetupSystem) {
        guard !asking else { return }
        asking = true
        Task {
            let allowed = await system.requestScreenTime()
            asking = false
            if allowed {
                self.allowed()
            } else {
                withShippedAnimation(Motion.fade) { declined = true }
            }
        }
    }

    /// Saves that access is allowed and goes on. If it can't be saved, the
    /// step stays, and tapping again (which no longer prompts) retries.
    private func allowed() {
        declined = false
        guard (try? model.updateDevice { $0.screenTimeAllowed = true }) != nil else { return }
        onboarding.finish()
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

#if DEBUG
#Preview("Screen Time") { ScreenTimeStep().onFixture(.notSetUp, inNavigationStack: false) }
#endif
