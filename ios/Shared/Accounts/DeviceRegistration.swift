// DeviceRegistration.swift
import Foundation
import CryptoKit

/// What this device last registered with the Worker and how it went. The
/// app keeps it on this device; it never syncs.
public struct RegistrationState: Codable, Equatable, Sendable {
    /// The Worker all of this is about. `nil`, from a build that didn't
    /// keep it, is production: every build talked to it then.
    public var worker: BackendEnvironment?
    /// A hash of the push token, environment and keys the Worker last
    /// accepted, so the same registration isn't sent twice.
    public var registered: String?
    /// The accounts whose key the Worker refused at the last registration.
    public var refused: [GitHubUserID: RefusedKeyCode] = [:]
    /// Failed attempts in a row, the last failure, and when to try again.
    public var failures = 0
    public var failure: RegistrationFailure?
    public var retryAt: Date?
    /// Until when the Worker asked this device to wait, if it did: its
    /// `retryAfter`, or the retry time of a rate limit that came without
    /// one.
    public var waitAskedUntil: Date?
    /// Linked accounts with no key on this device, and since when.
    public var keyMissingSince: [GitHubUserID: Date] = [:]

    public init() {}
}

/// Why a registration failed.
public enum RegistrationFailure: Codable, Equatable, Sendable {
    /// No answer from the Worker.
    case unreachable
    /// The Worker refused the whole call.
    case refused(ErrorCode)

    init(_ error: Error) {
        self = (error as? WorkerError)?.code.map(RegistrationFailure.refused) ?? .unreachable
    }
}

/// Registers this device with the Worker for the accounts it holds keys
/// for, so their commits reach it as pushes. It registers whenever the
/// push token, the set of keys or the push environment changed, and at
/// app open at most once a day. A failure is tried again with backoff. On
/// a device that moved to another Worker, it starts over with that one.
///
/// Each run reads the store and the keychain, and changes `state`, which
/// the caller keeps.
public struct DeviceRegistration: Sendable {
    /// What prompted a run.
    public enum Trigger: Sendable {
        /// The app opened or came back: also registers if the last one was
        /// a day ago.
        case appOpen
        /// The push token, the keys or the accounts may have changed.
        case changed
        /// The time to try again after a failure came.
        case retry
        /// The user asked to try again: registers a failure or a change
        /// now, unless the Worker asked to wait.
        case userAsked

        /// Which of two triggers to keep while a run is busy, the higher
        /// first. Before the retry time (`isDue`), the user asking is sent
        /// for a failure as well as a change, a change only for a change,
        /// and the others not at all.
        public var precedence: Int {
            switch self {
            case .userAsked: 2
            case .changed: 1
            case .appOpen, .retry: 0
            }
        }
    }

    public enum Outcome: Equatable, Sendable {
        case registered
        /// No key left here: the device was taken off the Worker.
        case unregistered
        case upToDate
        /// No push token yet, or no keychain to read (before the first
        /// unlock).
        case notReady
        /// A failure is waiting for its time to try again.
        case waiting(until: Date)
        case failed(RegistrationFailure)
    }

    /// At app open, a registration older than this is sent again.
    public static let dailyInterval: TimeInterval = 24 * 60 * 60
    /// How long a linked account may lack a key here before this device
    /// offers to reauthorize it: time for iCloud Keychain to bring it.
    public static let keyWait: TimeInterval = 5 * 60

    let register: @Sendable (RegisterRequest) async throws -> RegisterResponse
    let unregister: @Sendable (String) async throws -> Void
    let worker: BackendEnvironment
    let keys: LinkKeyStoring
    let store: SharedStore
    /// Decides the lock again after an account's state changed.
    let decideLock: @Sendable (SharedStore) -> Void

    public init(client: WorkerClient, keys: LinkKeyStoring = LinkKeyStore(), store: SharedStore) {
        self.init(register: { try await client.register($0) }, unregister: { try await client.unregister(pushToken: $0) },
                  keys: keys, store: store)
    }

    init(register: @escaping @Sendable (RegisterRequest) async throws -> RegisterResponse,
         unregister: @escaping @Sendable (String) async throws -> Void,
         worker: BackendEnvironment = .current, keys: LinkKeyStoring, store: SharedStore,
         decideLock: @escaping @Sendable (SharedStore) -> Void = AccountChanges.decideLock) {
        self.register = register
        self.unregister = unregister
        self.worker = worker
        self.keys = keys
        self.store = store
        self.decideLock = decideLock
    }

    /// Registers if it is due, with the push environment this build
    /// really uses.
    public func run(_ trigger: Trigger, environment: PushEnvironment, state: inout RegistrationState,
                    now: Date) async -> Outcome {
        guard Self.startOver(&state, with: worker, store: store) else { return .notReady }
        guard let settings = try? store.read(.settings), let device = try? store.read(.deviceSetup),
              let markers = try? store.read(.deviceMarkers), let pushToken = device.pushToken,
              let held = try? keys.allKeys() else {
            return .notReady
        }
        state.keyMissingSince = Self.keyMissingSince(settings, keys: held, before: state.keyMissingSince, now: now)
        let presented = Ingest.presented(settings, keys: held)
        let fingerprint = Self.fingerprint(pushToken: pushToken, environment: environment,
                                           keys: presented.map(\.key))
        // An account the Worker refused as needing reconnecting, or with the
        // App installed nowhere, works again, reconnected here or on another
        // device: the same keys are sent again so the Worker links it to
        // this device once more.
        let reconnected = state.refused.contains { account, code in
            code.accountState != nil && LinkedAccounts.entry(account, in: settings)?.state == .active
        }
        guard Self.isDue(fingerprint, state: state, changed: reconnected, registeredAt: markers.lastRegisteredAt,
                         trigger: trigger, now: now) else {
            if let retryAt = state.retryAt, now < retryAt { return .waiting(until: retryAt) }
            return .upToDate
        }

        if presented.isEmpty {
            // Nothing to register for. A device registered before is taken
            // off, so its last accounts stop pushing to it.
            guard state.registered != nil else { return .upToDate }
            do {
                try await unregister(pushToken)
            } catch WorkerError.worker(let body, _) where body.code == .notFound {
                // Already gone.
            } catch {
                return failed(error, state: &state, now: now)
            }
            _ = try? store.write { try Self.markRegistered($0, now: now) }
            succeeded(fingerprint, refused: [:], state: &state)
            return .unregistered
        }

        let request = RegisterRequest(deviceId: device.deviceID, pushToken: pushToken, environment: environment,
                                      linkKeys: presented.map(\.key))
        let response: RegisterResponse
        do {
            response = try await register(request)
        } catch {
            return failed(error, state: &state, now: now)
        }
        var reported: [WireAccount] = []
        var refused: [GitHubUserID: RefusedKeyCode] = [:]
        for (pair, result) in zip(presented, response.results) {
            switch result {
            case .linked(let account): reported.append(account)
            case .refused(let code): refused[pair.account] = code
            }
        }
        // Usernames and states the Worker reported, and GitHub's "needs
        // reconnecting" and "App installed nowhere", which are true on every
        // device. A key refused as unknown is this device's own matter
        // (`needingReauthorization`).
        let verdicts = refused.compactMapValues(\.accountState)
        let accountsChanged = try? store.write { transaction in
            let changed = try transaction.update(.settings) { settings in
                AccountChanges.apply(reported, refused: verdicts, to: &settings, at: now)
            }
            try transaction.update(.deviceSetup) { $0.pushEnvironment = environment }
            try Self.markRegistered(transaction, now: now)
            return changed
        }
        // An account's state can decide the lock: one installed nowhere
        // counts as not connected.
        if accountsChanged == true { decideLock(store) }
        succeeded(fingerprint, refused: refused, state: &state)
        return .registered
    }

    /// Forgets what another Worker answered, if `state` is about one: the
    /// device moved between a Debug build and a TestFlight or App Store
    /// build. What the store keeps of its answers goes too, so this Worker
    /// is asked for its whole log and told this device's state. False if
    /// the store can't be written: tried again at the next run.
    ///
    /// Every run does this, but the app does it at launch, and keeps
    /// `state`, before a catch-up can start: one running beside it would
    /// ask this Worker from the other's place in the log.
    @discardableResult
    public static func startOver(_ state: inout RegistrationState, with worker: BackendEnvironment = .current,
                                 store: SharedStore) -> Bool {
        if (state.worker ?? .production) != worker {
            do {
                try store.update(.deviceMarkers) { markers in
                    markers.lastCatchUpAt = nil
                    markers.logAsOf = nil
                    markers.lastRegisteredAt = nil
                    markers.registrationError = nil
                    markers.reportedState = nil
                }
            } catch {
                return false
            }
            state = RegistrationState()
        }
        state.worker = worker
        return true
    }

    private static func markRegistered(_ transaction: StoreTransaction, now: Date) throws {
        try transaction.update(.deviceMarkers) { markers in
            markers.lastRegisteredAt = now
            markers.registrationError = nil
        }
    }

    private func succeeded(_ fingerprint: String, refused: [GitHubUserID: RefusedKeyCode],
                           state: inout RegistrationState) {
        state.registered = fingerprint
        state.refused = refused
        state.failures = 0
        state.failure = nil
        state.retryAt = nil
        state.waitAskedUntil = nil
    }

    private func failed(_ error: Error, state: inout RegistrationState, now: Date) -> Outcome {
        let failure = RegistrationFailure(error)
        state.failures += 1
        state.failure = failure
        let retryAfter = (error as? WorkerError)?.retryAfter
        state.retryAt = now.addingTimeInterval(Self.backoff(failures: state.failures, retryAfter: retryAfter))
        state.waitAskedUntil = retryAfter.map(now.addingTimeInterval)
            ?? (failure == .refused(.rateLimited) ? state.retryAt : nil)
        if case .refused(let code) = failure {
            _ = try? store.update(.deviceMarkers) { $0.registrationError = code }
        }
        return .failed(failure)
    }

    // MARK: - Rules

    /// Identifies what a registration sends, without keeping the keys.
    static func fingerprint(pushToken: String, environment: PushEnvironment, keys: [LinkKey]) -> String {
        let text = ([pushToken, environment.rawValue] + keys.map(\.rawValue).sorted()).joined(separator: "\n")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether to register now. A change (`changed`, or another
    /// fingerprint) is sent at once, and so is a failure the user asks to
    /// try again, unless the Worker asked to wait; otherwise a failure
    /// waits for its retry time; and app open sends a registration a day
    /// old again.
    static func isDue(_ fingerprint: String, state: RegistrationState, changed: Bool = false, registeredAt: Date?,
                      trigger: Trigger, now: Date) -> Bool {
        let changed = changed || fingerprint != state.registered
        if let until = state.waitAskedUntil, now < until { return false }
        if let retryAt = state.retryAt, now < retryAt {
            return trigger == .userAsked || (trigger == .changed && changed)
        }
        if state.failure != nil || changed { return true }
        guard trigger == .appOpen else { return false }
        guard let registeredAt, registeredAt <= now else { return true }
        return now.timeIntervalSince(registeredAt) >= dailyInterval
    }

    /// When to run next unasked, and with which trigger: when the Worker's
    /// wait ends, as a change, so a change it held back goes then rather
    /// than at a later retry time; at the retry time; and when a missing
    /// key's wait ends, so the account is offered for reauthorizing.
    public static func nextWake(_ state: RegistrationState, now: Date) -> (at: Date, trigger: Trigger)? {
        let waits = [state.waitAskedUntil.map { ($0, Trigger.changed) }, state.retryAt.map { ($0, Trigger.retry) }]
        let keyWaits = state.keyMissingSince.values.map { ($0.addingTimeInterval(keyWait), Trigger.retry) }
        return (waits.compactMap { $0 } + keyWaits).filter { $0.0 > now }.min { $0.0 < $1.0 }
    }

    /// How long to wait after `failures` failures in a row: 30 seconds,
    /// doubling to an hour, or longer if the Worker asked.
    static func backoff(failures: Int, retryAfter: TimeInterval?) -> TimeInterval {
        let doubled = 30 * pow(2, Double(min(max(failures, 1), 8) - 1))
        return max(min(doubled, 60 * 60), retryAfter ?? 0)
    }

    /// Since when each linked account has had no key here. An account
    /// whose key arrived, or that was removed, drops out.
    static func keyMissingSince(_ settings: UserSettings, keys: [GitHubUserID: LinkKey],
                                before: [GitHubUserID: Date], now: Date) -> [GitHubUserID: Date] {
        var missing: [GitHubUserID: Date] = [:]
        for account in LinkedAccounts.linked(settings) where keys[account.id] == nil {
            missing[account.id] = before[account.id] ?? now
        }
        return missing
    }

    /// The linked accounts this device can reauthorize: its key was refused
    /// as unknown, or it never arrived here after `keyWait`. Says nothing
    /// about which device connected them.
    public static func needingReauthorization(_ settings: UserSettings, state: RegistrationState,
                                              now: Date) -> [GitHubUserID] {
        LinkedAccounts.linked(settings).map(\.id).filter { id in
            if state.refused[id] == .badLinkKey { return true }
            guard let since = state.keyMissingSince[id] else { return false }
            return now.timeIntervalSince(since) >= keyWait
        }
    }
}

extension RefusedKeyCode {
    /// The account state a refusal stands for, which is GitHub's verdict and
    /// true on every device; `nil` for an unknown key, this device's own
    /// matter.
    var accountState: LinkedAccount.State? {
        switch self {
        case .badLinkKey: return nil
        case .needsReconnect: return .needsReconnect
        case .appNotInstalled: return .appNotInstalled
        }
    }
}
