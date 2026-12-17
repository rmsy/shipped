// AccountRemoval.swift
import Foundation

/// Removes a linked account: from the Worker first, which deletes every
/// key, device link and log row it has, then its link key (on every
/// device, through iCloud Keychain), this device's GitHub token and its
/// entry in the settings, which stays marked removed. Asks nothing.
/// Commits it counted stay in history, and today's count doesn't change:
/// a commit counts if its account was linked when it arrived.
public struct AccountRemoval: Sendable {
    public enum Outcome: Equatable, Sendable {
        case removed
        /// No answer from the Worker, or it refused: nothing changed, so
        /// the user can try again.
        case failed(RegistrationFailure)
        /// The keychain couldn't be read (before the first unlock, say):
        /// nothing changed, so the user can try again.
        case keychainUnavailable
        /// The Worker and the keychain forgot it, but the settings couldn't
        /// be written. Trying again finishes it.
        case notSaved
    }

    let remove: @Sendable (GitHubUserID, LinkKey) async throws -> Void
    let keys: LinkKeyStoring
    let tokens: GitHubTokenStoring
    let store: SharedStore

    public init(client: WorkerClient, keys: LinkKeyStoring = LinkKeyStore(),
                tokens: GitHubTokenStoring = GitHubTokenStore(), store: SharedStore) {
        self.init(remove: { try await client.remove(account: $0, linkKey: $1) }, keys: keys, tokens: tokens,
                  store: store)
    }

    init(remove: @escaping @Sendable (GitHubUserID, LinkKey) async throws -> Void, keys: LinkKeyStoring,
         tokens: GitHubTokenStoring, store: SharedStore) {
        self.remove = remove
        self.keys = keys
        self.tokens = tokens
        self.store = store
    }

    /// Removes `account` at `now`. Without a key here, the Worker can't be
    /// asked, so the removal is local and reaches the other devices
    /// through iCloud; the Worker keeps the account until a device with its
    /// key removes it or its links lapse.
    public func run(_ account: GitHubUserID, now: Date) async -> Outcome {
        let key: LinkKey?
        do {
            key = try keys.key(for: account)
        } catch {
            // Deleting a key that is there but unreadable would lose the
            // only way to remove the account from the Worker.
            return .keychainUnavailable
        }
        if let key {
            do {
                try await remove(account, key)
            } catch WorkerError.worker(let body, _) where body.code == .badLinkKey || body.code == .notFound {
                // Already gone from the Worker.
            } catch {
                return .failed(RegistrationFailure(error))
            }
        }
        // The Worker no longer knows it: whatever fails below only leaves
        // a dead key or token behind, which nothing presents again.
        try? keys.delete(for: account)
        try? tokens.delete(for: account)
        do {
            _ = try store.update(.settings) { settings in
                LinkedAccounts.removed(account, at: now, in: &settings)
            }
        } catch {
            return .notSaved
        }
        return .removed
    }
}
