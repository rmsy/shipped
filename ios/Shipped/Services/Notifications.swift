// Notifications.swift
// The one place that knows whether iOS lets Shipped notify, asks for it,
// keeps the notification choice in step with it, and tells the Worker this
// device's push mode whenever the choice, this device's switch or the
// permission changes.
import SharedKit
import SwiftUI
import UserNotifications

/// Whether iOS lets Shipped show notifications on this device.
enum NotificationPermission: String, Hashable, Sendable {
    /// Never asked: Apple's prompt can still show.
    case notAsked
    /// Allowed, provisional and ephemeral included.
    case allowed
    /// Turned off, in Apple's prompt or in iOS Settings.
    case denied
}

/// iOS's side of notifications: what it allows, its prompt, and the Worker
/// call that carries the push mode. Fixture runs get a fake.
@MainActor
protocol NotificationSystem: AnyObject, Sendable {
    func permission() async -> NotificationPermission
    /// Shows Apple's prompt, which iOS shows once; true if notifications are
    /// allowed after it.
    func ask() async -> Bool
    /// Tells the Worker this device's state, push mode included, if it
    /// changed since the Worker last accepted it. Quiet when it fails.
    func reportState() async
    /// The permission as this device last saw it, kept on this device, so
    /// iOS turning notifications off is acted on once, when it happens.
    var lastSeen: NotificationPermission? { get set }
}

/// The rules, without iOS or the store.
enum NotificationRules {
    /// Whether to show Apple's prompt before saving: only for a choice that
    /// notifies, on a device whose switch is on, when iOS hasn't asked yet.
    static func asks(for choice: NotificationChoice, notifyOnThisDevice: Bool,
                     permission: NotificationPermission) -> Bool {
        choice != .never && notifyOnThisDevice && permission == .notAsked
    }

    /// The choice to save in place of the current one when iOS has just
    /// turned notifications off, or `nil` to leave it: Never, when this
    /// device's switch is on and it last saw them on (or never looked).
    /// Only once: the choice is synced, so a style picked on another device
    /// afterwards stays. A device whose switch is off doesn't notify anyway,
    /// so it leaves the choice to the user's other devices. Turning
    /// notifications back on in iOS leaves Never as it is.
    static func choiceAfterIOS(_ choice: NotificationChoice, notifyOnThisDevice: Bool,
                               permission: NotificationPermission,
                               lastSeen: NotificationPermission?) -> NotificationChoice? {
        permission == .denied && lastSeen != .denied && notifyOnThisDevice && choice != .never ? .never : nil
    }
}

/// Changes the notification choice and this device's switch, asking iOS
/// first when they call for it, and follows iOS when notifications are
/// turned off there. The Worker hears this device's push mode after each
/// change: a settings save reports it through `StoreSource`, and the switch
/// and the trial reminder's ask report it here. Screens make one from the
/// model; nothing here is kept between calls.
@MainActor
struct NotificationService {
    let model: AppModel
    let system: NotificationSystem

    init(model: AppModel, system: NotificationSystem? = nil) {
        self.model = model
        self.system = system ?? model.notificationSystem
    }

    private var notifiesHere: Bool { model.device?.notifyOnThisDevice ?? false }

    /// Reads what iOS allows now. If it turned notifications off on a device
    /// that notifies, the choice quietly becomes Never. Runs on each open
    /// and return to the foreground, and when Notifications shows. Reports
    /// nothing itself: the catch-up on foreground already does, and a
    /// permission change matters to the push mode only through that save.
    @discardableResult
    func follow() async -> NotificationPermission {
        let permission = await system.permission()
        if let choice = NotificationRules.choiceAfterIOS(model.settings.notifications.value,
                                                        notifyOnThisDevice: notifiesHere, permission: permission,
                                                        lastSeen: system.lastSeen) {
            // Quiet: if it fails, the change isn't marked seen, so the next
            // open tries again.
            guard (try? model.setSetting(\.notifications, to: choice)) != nil else { return permission }
        }
        system.lastSeen = permission
        return permission
    }

    /// Saves `choice`. A choice that notifies shows Apple's prompt first if
    /// iOS hasn't asked yet and this device's switch is on; declining it
    /// saves Never. Returns the permission after.
    @discardableResult
    func choose(_ choice: NotificationChoice) async throws -> NotificationPermission {
        let before = await system.permission()
        let permission = await currentPermission(askingIf: {
            NotificationRules.asks(for: choice, notifyOnThisDevice: notifiesHere, permission: $0)
        })
        let declined = before == .notAsked && permission == .denied
        let saved = declined ? .never : choice
        // The store reports a settings save to the Worker.
        try model.setSetting(\.notifications, to: saved)
        return permission
    }

    /// Turns "Notify on this device" on or off. Turning it on with a choice
    /// that notifies shows Apple's prompt first if iOS hasn't asked yet;
    /// declining it, or notifications already off in iOS, leaves the switch
    /// off. Returns the permission after.
    @discardableResult
    func setNotifyOnThisDevice(_ on: Bool) async throws -> NotificationPermission {
        let permission = await currentPermission(askingIf: {
            on && NotificationRules.asks(for: model.settings.notifications.value, notifyOnThisDevice: true,
                                         permission: $0)
        })
        let saved = on && permission != .denied
        if saved != notifiesHere {
            try model.changeDevice { $0.notifyOnThisDevice = saved }
        }
        await system.reportState()
        return permission
    }

    /// For the trial reminder (#52): asks iOS if it hasn't asked yet, and
    /// never changes the choice, so a user on Never stays on Never and gets
    /// only that reminder. True if notifications are allowed.
    func askForTrialReminder() async -> Bool {
        let permission = await currentPermission(askingIf: { $0 == .notAsked })
        await system.reportState()
        return permission == .allowed
    }

    /// What iOS allows, after showing Apple's prompt if `asks` says to for
    /// the permission before it.
    private func currentPermission(askingIf asks: (NotificationPermission) -> Bool) async -> NotificationPermission {
        let permission = await system.permission()
        guard asks(permission) else { return permission }
        let answer: NotificationPermission = await system.ask() ? .allowed : .denied
        system.lastSeen = answer
        return answer
    }
}

extension AppModel {
    /// The system notifications go through: a fake on fixture data, so
    /// previews, UI tests and the scene launcher never ask iOS.
    var notificationSystem: NotificationSystem {
        #if DEBUG
        if runsOnFixture { return FakeNotificationSystem.starting(.allowed) }
        #endif
        return LiveNotificationSystem.shared
    }
}

extension EnvironmentValues {
    /// Stands in for the model's notification system, for a scene that
    /// starts from another permission. `nil` uses the model's.
    @Entry var notificationSystem: NotificationSystem? = nil
}

/// iOS itself: the notification center, and the Worker through
/// `Ingest.reportState`.
@MainActor
final class LiveNotificationSystem: NotificationSystem {
    static let shared = LiveNotificationSystem()

    func permission() async -> NotificationPermission {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: return .notAsked
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .denied
        @unknown default: return .denied
        }
    }

    func ask() async -> Bool {
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return granted == true
    }

    func reportState() async {
        guard let store = try? SharedStore.open() else { return }
        await Ingest.reportState(store: store)
    }

    private static let lastSeenKey = "notifications.lastSeenPermission"

    var lastSeen: NotificationPermission? {
        get { UserDefaults.standard.string(forKey: Self.lastSeenKey).flatMap(NotificationPermission.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: Self.lastSeenKey) }
    }
}

extension View {
    /// Follows iOS each time the app comes to the foreground: if
    /// notifications were turned off there, the choice quietly becomes
    /// Never, and the Worker hears the push mode. The root view runs it.
    func followsNotificationPermission() -> some View {
        modifier(FollowNotificationPermission())
    }
}

private struct FollowNotificationPermission: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task { await NotificationService(model: model).follow() }
        }
    }
}

#if DEBUG
/// Stands in for iOS on fixture data. It starts from a permission and asks
/// as iOS does, once: the prompt is drawn by `.notificationPrompts(_:)`,
/// marked as a demo, and the answer is kept. It reports nothing.
@MainActor
@Observable
final class FakeNotificationSystem: NotificationSystem {
    private(set) var current: NotificationPermission
    @ObservationIgnored var lastSeen: NotificationPermission?
    /// Whether the demo prompt is up.
    private(set) var isAsking = false
    @ObservationIgnored private var waiting: CheckedContinuation<Bool, Never>?

    init(_ permission: NotificationPermission) {
        current = permission
    }

    /// One fake for each starting permission, kept for the process, so a
    /// screen's answer stays while the scene runs.
    static func starting(_ permission: NotificationPermission) -> FakeNotificationSystem {
        if let fake = shared[permission] { return fake }
        let fake = FakeNotificationSystem(permission)
        shared[permission] = fake
        return fake
    }

    private static var shared: [NotificationPermission: FakeNotificationSystem] = [:]

    func permission() async -> NotificationPermission { current }

    func ask() async -> Bool {
        guard current == .notAsked else { return current == .allowed }
        // A second prompt can't show while one is up.
        guard waiting == nil else { return false }
        let allowed = await withCheckedContinuation { continuation in
            waiting = continuation
            isAsking = true
        }
        return allowed
    }

    func reportState() async {}

    /// The user tapped one of the demo prompt's buttons.
    func answer(_ allowed: Bool) {
        guard let waiting else { return }
        current = allowed ? .allowed : .denied
        isAsking = false
        self.waiting = nil
        waiting.resume(returning: allowed)
    }
}

#endif

extension View {
    /// Draws the fake system's prompt on fixture data; does nothing
    /// otherwise.
    @ViewBuilder
    func notificationPrompts(_ system: NotificationSystem) -> some View {
        #if DEBUG
        if let fake = system as? FakeNotificationSystem {
            modifier(FakeNotificationPrompt(fake: fake))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if DEBUG
/// The fake's prompt, as an alert worded like Apple's. Debug only, so the
/// words aren't localised.
private struct FakeNotificationPrompt: ViewModifier {
    let fake: FakeNotificationSystem

    func body(content: Content) -> some View {
        content
            .alert(Text(verbatim: "“Shipped” Would Like to Send You Notifications"), isPresented: Binding(
                get: { fake.isAsking },
                set: { shown in if !shown { fake.answer(false) } }
            )) {
                Button(role: .cancel) { fake.answer(false) } label: { Text(verbatim: "Don’t Allow") }
                Button { fake.answer(true) } label: { Text(verbatim: "Allow") }
            } message: {
                Text(verbatim: "Demo: stands in for Apple’s prompt on fixture data.")
            }
    }
}
#endif
