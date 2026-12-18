// SetupSystem.swift
// What steps 9 and 10 ask iOS for: Screen Time access. Step 11 asks for
// permission to notify through `NotificationService`, the one place that
// does. Fixture runs (previews, UI tests, the scene launcher) get fakes
// that draw their own prompts, so the steps can be walked in the simulator.
import FamilyControls
import Observation
import SwiftUI

/// Screen Time access, from iOS or a fake.
@MainActor
protocol SetupSystem: AnyObject {
    /// Whether Screen Time access is allowed now, as after the user turned
    /// it on in Settings.
    var isScreenTimeAllowed: Bool { get }
    /// Shows Apple's Screen Time prompt; true once access is allowed.
    func requestScreenTime() async -> Bool
}

extension AppModel {
    /// The system the setup steps ask: a fake on fixture data.
    var setupSystem: SetupSystem {
        #if DEBUG
        if runsOnFixture { return FakeSetupSystem.shared }
        #endif
        return LiveSetupSystem.shared
    }

    /// The notification system step 11 asks through: on fixture data a
    /// fake that hasn't asked yet, as on a new install, so its demo prompt
    /// shows once each launch, as iOS's does once.
    var setupNotificationSystem: NotificationSystem {
        #if DEBUG
        if runsOnFixture { return FakeNotificationSystem.starting(.notAsked) }
        #endif
        return notificationSystem
    }
}

/// iOS itself: Family Controls for this device's own user.
@MainActor
final class LiveSetupSystem: SetupSystem {
    static let shared = LiveSetupSystem()

    var isScreenTimeAllowed: Bool {
        AuthorizationCenter.shared.authorizationStatus == .approved
    }

    func requestScreenTime() async -> Bool {
        // Allowing returns, and the status can lag behind it. Declining
        // throws, as do a missing passcode, restrictions and another app
        // already managing Screen Time: each one leaves access off, and the
        // step offers the same way on.
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            return true
        } catch {
            return isScreenTimeAllowed
        }
    }
}

#if DEBUG
/// Stands in for iOS on fixture data. Each request shows a prompt drawn by
/// `.setupPrompts()`, marked as a demo, and waits for its answer. Screen
/// Time is asked again until it is allowed.
@MainActor
@Observable
final class FakeSetupSystem: SetupSystem {
    static let shared = FakeSetupSystem()

    /// Whether the prompt is on screen.
    private(set) var isAsking = false
    private(set) var isScreenTimeAllowed = false
    @ObservationIgnored private var waiting: CheckedContinuation<Bool, Never>?

    func requestScreenTime() async -> Bool {
        if isScreenTimeAllowed { return true }
        // A prompt already up is declined, as a second one can't show.
        answer(false)
        isScreenTimeAllowed = await withCheckedContinuation { continuation in
            waiting = continuation
            isAsking = true
        }
        return isScreenTimeAllowed
    }

    /// The user tapped one of the prompt's buttons.
    func answer(_ allowed: Bool) {
        isAsking = false
        let waiting = waiting
        self.waiting = nil
        waiting?.resume(returning: allowed)
    }
}
#endif

extension View {
    /// Draws the fake system's prompts on fixture data; does nothing
    /// otherwise.
    func setupPrompts(_ system: SetupSystem) -> some View {
        #if DEBUG
        modifier(FakePromptsModifier(fake: system as? FakeSetupSystem))
        #else
        self
        #endif
    }
}

#if DEBUG
/// The fake's prompt, as an alert worded like Apple's. Debug only, so the
/// words aren't localised.
private struct FakePromptsModifier: ViewModifier {
    let fake: FakeSetupSystem?

    func body(content: Content) -> some View {
        if let fake {
            content
                .alert(Text(verbatim: "“Shipped” Would Like to Access Screen Time"), isPresented: isPresented(fake)) {
                    Button(role: .cancel) { fake.answer(false) } label: { Text(verbatim: "Don’t Allow") }
                    Button { fake.answer(true) } label: { Text(verbatim: "Continue") }
                } message: {
                    Text(verbatim: "Demo: stands in for Apple’s prompt on fixture data.")
                }
        } else {
            content
        }
    }

    /// Up while the fake waits. Dismissing it any other way declines.
    private func isPresented(_ fake: FakeSetupSystem) -> Binding<Bool> {
        Binding(
            get: { fake.isAsking },
            set: { shown in if !shown, fake.isAsking { fake.answer(false) } }
        )
    }
}
#endif
