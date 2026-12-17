// SetupSystem.swift
// What steps 9 to 11 ask iOS for: Screen Time access and permission to
// notify. Fixture runs (previews, UI tests, the scene launcher) get a fake
// that draws its own prompts, so the steps can be walked in the simulator.
import FamilyControls
import Observation
import SwiftUI
import UserNotifications

/// Screen Time access and notification permission, from iOS or a fake.
@MainActor
protocol SetupSystem: AnyObject {
    /// Whether Screen Time access is allowed now, as after the user turned
    /// it on in Settings.
    var isScreenTimeAllowed: Bool { get }
    /// Shows Apple's Screen Time prompt; true once access is allowed.
    func requestScreenTime() async -> Bool
    /// Shows Apple's notification prompt, which iOS shows only once; true
    /// if notifications are allowed.
    func requestNotifications() async -> Bool
}

extension AppModel {
    /// The system the setup steps ask: a fake on fixture data.
    var setupSystem: SetupSystem {
        #if DEBUG
        if runsOnFixture { return FakeSetupSystem.shared }
        #endif
        return LiveSetupSystem.shared
    }
}

/// iOS itself: Family Controls for this device's own user, and the
/// notification centre.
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

    func requestNotifications() async -> Bool {
        let granted = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])
        return granted == true
    }
}

#if DEBUG
/// Stands in for iOS on fixture data. Each request shows a prompt drawn by
/// `.setupPrompts()`, marked as a demo, and waits for its answer. Like iOS,
/// it asks about notifications once per launch and then gives the same
/// answer; Screen Time is asked again until it is allowed.
@MainActor
@Observable
final class FakeSetupSystem: SetupSystem {
    static let shared = FakeSetupSystem()

    enum Prompt: Hashable {
        case screenTime
        case notifications
    }

    /// The prompt on screen, if any.
    private(set) var prompt: Prompt?
    private(set) var isScreenTimeAllowed = false
    @ObservationIgnored private var notificationsAnswer: Bool?
    @ObservationIgnored private var waiting: CheckedContinuation<Bool, Never>?

    func requestScreenTime() async -> Bool {
        if isScreenTimeAllowed { return true }
        isScreenTimeAllowed = await ask(.screenTime)
        return isScreenTimeAllowed
    }

    func requestNotifications() async -> Bool {
        if let notificationsAnswer { return notificationsAnswer }
        let answer = await ask(.notifications)
        notificationsAnswer = answer
        return answer
    }

    /// The user tapped one of the prompt's buttons.
    func answer(_ allowed: Bool) {
        prompt = nil
        let waiting = waiting
        self.waiting = nil
        waiting?.resume(returning: allowed)
    }

    private func ask(_ prompt: Prompt) async -> Bool {
        // A prompt already up is declined, as a second one can't show.
        answer(false)
        return await withCheckedContinuation { continuation in
            waiting = continuation
            self.prompt = prompt
        }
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
/// The fake's prompts, as alerts worded like Apple's. Debug only, so the
/// words aren't localised.
private struct FakePromptsModifier: ViewModifier {
    let fake: FakeSetupSystem?

    func body(content: Content) -> some View {
        if let fake {
            content
                .alert(title(fake.prompt), isPresented: isPresented(fake)) {
                    Button(role: .cancel) { fake.answer(false) } label: { Text(verbatim: "Don’t Allow") }
                    Button { fake.answer(true) } label: {
                        Text(verbatim: fake.prompt == .screenTime ? "Continue" : "Allow")
                    }
                } message: {
                    Text(verbatim: "Demo: stands in for Apple’s prompt on fixture data.")
                }
        } else {
            content
        }
    }

    private func title(_ prompt: FakeSetupSystem.Prompt?) -> Text {
        switch prompt {
        case .screenTime: return Text(verbatim: "“Shipped” Would Like to Access Screen Time")
        case .notifications: return Text(verbatim: "“Shipped” Would Like to Send You Notifications")
        case nil: return Text(verbatim: "")
        }
    }

    /// Up while the fake waits. Dismissing it any other way declines.
    private func isPresented(_ fake: FakeSetupSystem) -> Binding<Bool> {
        Binding(
            get: { fake.prompt != nil },
            set: { shown in if !shown, fake.prompt != nil { fake.answer(false) } }
        )
    }
}
#endif
