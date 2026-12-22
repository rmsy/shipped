// PushRegistration.swift
import Foundation
import Observation
import UIKit
import SharedKit

/// Keeps this device registered with the Worker for the accounts it holds
/// link keys for (`DeviceRegistration`), and their GitHub tokens refreshed
/// (`AccountRefresh`). It registers when the push token, the keys or the
/// push environment change, and when the app opens or comes back, at most
/// once a day; a failure is tried again with backoff and shows in
/// `status`. With each check it also finishes on the Worker the removals
/// that arrived through iCloud for accounts it holds keys for
/// (`AccountRemoval.finish`).
///
/// What it last sent, when it refreshed and the removals it has seen are
/// kept on this device, in the app's own defaults.
@MainActor
@Observable
final class PushRegistration {
    static let shared = PushRegistration()

    /// What screens show (#123, #104).
    struct Status: Equatable {
        /// Failed registrations in a row, and the last one's reason. Zero
        /// once one succeeds.
        var failures = 0
        var failure: RegistrationFailure?
        /// Linked accounts this device can reauthorize: its key was refused
        /// or hasn't arrived.
        var reauthorize: [GitHubUserID] = []
    }

    private(set) var status = Status()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var client: WorkerClient?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var queued: DeviceRegistration.Trigger?
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var finishing = false
    @ObservationIgnored private var wake: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private static let stateKey = "pushRegistration.state"
    private static let refreshKey = "accountRefresh.state"
    private static let removalKey = "accountRemoval.state"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Starts with the app's Worker client: registers and refreshes now if
    /// due, and again whenever the app comes back or the settings change.
    func start(client: WorkerClient) {
        guard self.client == nil else { return }
        self.client = client
        startOver()
        Self.forgetVersion01Token()
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in await PushRegistration.shared.check(.appOpen) }
        })
        // Linked accounts arriving through iCloud may bring keys with them,
        // a removal may need finishing on the Worker, and a push or the log
        // may report a renamed account.
        observers.append(NotificationCenter.default.addObserver(
            forName: SharedStore.didChange, object: nil, queue: .main
        ) { notification in
            guard SharedStore.Change(notification)?.mayInclude(.settings) == true else { return }
            Task { @MainActor in await PushRegistration.shared.check(.changed) }
        })
        Task { await check(.appOpen) }
    }

    /// Starts over with `worker` if the last build on this device talked to
    /// another. Done and kept at once, before a catch-up or a registration.
    func startOver(with worker: BackendEnvironment = .current,
                   open: () throws -> SharedStore = { try SharedStore.open() }) {
        var state = load(RegistrationState.self, Self.stateKey) ?? RegistrationState()
        guard state.worker != worker, let store = try? open(),
              DeviceRegistration.startOver(&state, with: worker, store: store) else { return }
        save(state, Self.stateKey)
    }

    /// 0.1 kept one signed-in GitHub token pair in the keychain. Nothing
    /// reads it now: each linked account has its own (`GitHubTokenStore`).
    private static func forgetVersion01Token() {
        try? KeychainStore().deleteAll()
    }

    /// APNs gave this device a push token.
    func pushTokenReceived(_ token: String) {
        _ = try? SharedStore.open().update(.deviceSetup) { device in
            if device.pushToken != token { device.pushToken = token }
        }
        Task { await register(.changed) }
    }

    /// This device's link keys changed: connected, reauthorized or removed.
    func keysChanged() {
        Task { await register(.changed) }
    }

    /// The user asked to try again (#123's card): registers now, without
    /// waiting for the next retry, unless the Worker asked to wait. Returns
    /// once it is done, or at once if a registration is already running.
    func tryAgain() async {
        await register(.userAsked)
    }

    private func check(_ trigger: DeviceRegistration.Trigger) async {
        await register(trigger)
        await finishRemovals()
        await refreshAccounts()
    }

    /// Registers if due. Runs one at a time; a trigger that comes in
    /// meanwhile runs after.
    private func register(_ trigger: DeviceRegistration.Trigger) async {
        guard let client else { return }
        guard !running else {
            if trigger.precedence >= queued?.precedence ?? 0 { queued = trigger }
            return
        }
        running = true
        defer { running = false }
        var next: DeviceRegistration.Trigger? = trigger
        while let trigger = next {
            queued = nil
            guard let store = try? SharedStore.open() else { return }
            var state = load(RegistrationState.self, Self.stateKey) ?? RegistrationState()
            let now = Date()
            _ = await DeviceRegistration(client: client, store: store)
                .run(trigger, environment: ProvisionedPushEnvironment.current, state: &state, now: now)
            save(state, Self.stateKey)
            show(state, settings: (try? store.read(.settings)) ?? .initial, now: now)
            next = queued
        }
    }

    /// Shows `state`, and wakes up when the Worker's wait or the retry
    /// time ends, or a missing key's wait (`DeviceRegistration.nextWake`).
    private func show(_ state: RegistrationState, settings: UserSettings, now: Date) {
        let shown = Status(failures: state.failures, failure: state.failure,
                           reauthorize: DeviceRegistration.needingReauthorization(settings, state: state, now: now))
        if shown != status { status = shown }

        wake?.cancel()
        guard let next = DeviceRegistration.nextWake(state, now: now) else { return }
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.at.timeIntervalSince(now)))
            guard !Task.isCancelled else { return }
            await self?.register(next.trigger)
        }
    }

    /// Refreshes the accounts that are due, with this device's tokens.
    private func refreshAccounts() async {
        guard let client, !refreshing, let store = try? SharedStore.open() else { return }
        refreshing = true
        defer { refreshing = false }
        var state = load(RefreshState.self, Self.refreshKey) ?? RefreshState()
        await AccountRefresh(client: client, store: store).run(state: &state, now: Date())
        save(state, Self.refreshKey)
    }

    /// Finishes on the Worker the removals made on a device with no key for
    /// the account; one that fails is tried again at the next check.
    private func finishRemovals() async {
        guard let client, !finishing, let store = try? SharedStore.open() else { return }
        finishing = true
        defer { finishing = false }
        let removal = AccountRemoval(client: client, store: store)
        let loaded = load(RemovalState.self, Self.removalKey) ?? RemovalState()
        var state = loaded
        // Kept before the Worker is called, so a pass cut short still knows
        // which keys came later.
        removal.see(&state, now: Date())
        if state != loaded { save(state, Self.removalKey) }
        let seen = state
        await removal.finish(state: &state, now: Date())
        if state != seen { save(state, Self.removalKey) }
    }

    private func load<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func save<Value: Encodable>(_ value: Value, _ key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }
}
