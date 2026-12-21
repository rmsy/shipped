// AccountRefresh.swift
import Foundation

/// When each account was last refreshed on this device, and the username
/// it had then. The app keeps it on this device; it never syncs.
public struct RefreshState: Codable, Equatable, Sendable {
    public var refreshedAt: [GitHubUserID: Date] = [:]
    public var logins: [GitHubUserID: String] = [:]

    public init() {}
}

/// Refreshes each linked account this device holds a GitHub token for: the
/// token itself if it is close to expiring, then the Worker's refresh, so a
/// renamed account or a new installation is picked up. About daily, and at
/// once for an account whose username changed under it. A token that no
/// longer works stops this quietly; nothing locks.
public struct AccountRefresh: Sendable {
    /// How long a refresh lasts.
    public static let interval: TimeInterval = 20 * 60 * 60

    public enum Outcome: Equatable, Sendable {
        case refreshed
        /// The token expired or was revoked. Tried again, quietly, only
        /// after `interval`, until this device reauthorizes.
        case tokenStopped
        /// GitHub no longer lets Shipped read the account.
        case needsReconnect
        /// The token reaches no installation of the GitHub App.
        case appNotInstalled
        /// No answer, or another refusal: tried again next time.
        case failed
    }

    let accessToken: @Sendable (GitHubUserID) async throws -> String
    let refresh: @Sendable (GitHubUserID, RefreshRequest, LinkKey) async throws -> RefreshResponse
    let tokens: GitHubTokenStoring
    let keys: LinkKeyStoring
    let store: SharedStore
    /// Decides the lock again after an account's state changed.
    let decideLock: @Sendable (SharedStore) -> Void

    /// Refreshes with `client`, and each account's tokens through its own
    /// `TokenManager`, which renews them through the Worker.
    public init(client: WorkerClient, tokens: GitHubTokenStoring = GitHubTokenStore(),
                keys: LinkKeyStoring = LinkKeyStore(), store: SharedStore) {
        self.init(accessToken: { account in
            try await tokens.manager(for: account, client: client).currentAccessToken()
        }, refresh: { try await client.refresh(account: $0, $1, linkKey: $2) }, tokens: tokens, keys: keys, store: store)
    }

    init(accessToken: @escaping @Sendable (GitHubUserID) async throws -> String,
         refresh: @escaping @Sendable (GitHubUserID, RefreshRequest, LinkKey) async throws -> RefreshResponse,
         tokens: GitHubTokenStoring, keys: LinkKeyStoring, store: SharedStore,
         decideLock: @escaping @Sendable (SharedStore) -> Void = AccountChanges.decideLock) {
        self.accessToken = accessToken
        self.refresh = refresh
        self.tokens = tokens
        self.keys = keys
        self.store = store
        self.decideLock = decideLock
    }

    /// Refreshes every account that is due, with a token and a key here.
    @discardableResult
    public func run(state: inout RefreshState, now: Date) async -> [GitHubUserID: Outcome] {
        guard let settings = try? store.read(.settings), let held = try? tokens.accounts(),
              let keys = try? keys.allKeys() else { return [:] }
        var outcomes: [GitHubUserID: Outcome] = [:]
        for account in Self.due(settings, state: state, tokens: held, now: now) {
            guard let key = keys[account.id] else { continue }
            let outcome = await refresh(account, key: key, now: now)
            if outcome != .failed {
                state.refreshedAt[account.id] = now
            }
            state.logins[account.id] = (try? store.read(.settings))?.accounts.first { $0.id == account.id }?.login
                ?? account.login
            outcomes[account.id] = outcome
        }
        return outcomes
    }

    private func refresh(_ account: LinkedAccount, key: LinkKey, now: Date) async -> Outcome {
        let token: String
        do {
            token = try await accessToken(account.id)
        } catch {
            return Self.stopsTheToken(error) ? .tokenStopped : .failed
        }
        let reported: WireAccount
        let outcome: Outcome
        do {
            reported = try await refresh(account.id, RefreshRequest(githubToken: token), key).account
            outcome = .refreshed
        } catch let error as WorkerError {
            switch error.code {
            case .githubTokenInvalid?:
                return .tokenStopped
            case .needsReconnect?, .appNotInstalled?:
                let notInstalled = error.code == .appNotInstalled
                reported = WireAccount(id: account.id, login: account.login,
                                       state: notInstalled ? .appNotInstalled : .needsReconnect)
                outcome = notInstalled ? .appNotInstalled : .needsReconnect
            default:
                return .failed
            }
        } catch {
            return .failed
        }
        let changed = try? store.update(.settings) { settings in
            AccountChanges.apply([reported], refused: [:], to: &settings, at: now)
        }
        // An account's state can decide the lock: one installed nowhere
        // counts as not connected.
        if changed == true { decideLock(store) }
        return outcome
    }

    /// Whether renewing the token failed because GitHub no longer accepts
    /// it, rather than for want of an answer.
    static func stopsTheToken(_ error: Error) -> Bool {
        switch error as? TokenManagerError {
        case .notSignedIn?, .oauthError?: return true
        case .tokenRequestFailed(let status, _)?: return [400, 401, 403].contains(status)
        case .invalidResponse?, nil: return false
        }
    }

    /// The linked accounts to refresh now: with a token here, and never
    /// refreshed, refreshed `interval` ago, or renamed since.
    static func due(_ settings: UserSettings, state: RefreshState, tokens: Set<GitHubUserID>,
                    now: Date) -> [LinkedAccount] {
        LinkedAccounts.linked(settings).filter { account in
            guard tokens.contains(account.id) else { return false }
            if let known = state.logins[account.id], known != account.login { return true }
            guard let last = state.refreshedAt[account.id], last <= now else { return true }
            return now.timeIntervalSince(last) >= interval
        }
    }
}
