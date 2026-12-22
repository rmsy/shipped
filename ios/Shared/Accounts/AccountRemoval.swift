// AccountRemoval.swift
import Foundation
import CryptoKit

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

    /// Asks the Worker to remove an account. The date is when a removal
    /// being finished was made; nil for one the user makes now.
    typealias Remove = @Sendable (GitHubUserID, LinkKey, Date?) async throws -> Void

    let remove: Remove
    let keys: LinkKeyStoring
    let tokens: GitHubTokenStoring
    let store: SharedStore

    public init(client: WorkerClient, keys: LinkKeyStoring = LinkKeyStore(),
                tokens: GitHubTokenStoring = GitHubTokenStore(), store: SharedStore) {
        self.init(remove: { try await client.remove(account: $0, linkKey: $1, removedAt: $2) }, keys: keys,
                  tokens: tokens, store: store)
    }

    init(remove: @escaping Remove, keys: LinkKeyStoring, tokens: GitHubTokenStoring, store: SharedStore) {
        self.remove = remove
        self.keys = keys
        self.tokens = tokens
        self.store = store
    }

    /// Removes `account` at `now`. Without a key here, the Worker can't be
    /// asked, so the removal is local and reaches the other devices
    /// through iCloud; the first of them that holds the account's key
    /// finishes it on the Worker (`finish(state:now:)`).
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
                try await remove(account, key, nil)
            } catch let error where Self.isGone(error) {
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

    /// Whether the Worker refused because it no longer knows the account.
    static func isGone(_ error: Error) -> Bool {
        guard case WorkerError.worker(let body, _) = error else { return false }
        return body.code == .badLinkKey || body.code == .notFound
    }
}

/// The removals this device has seen in the synced settings, and the key it
/// holds for each. The app keeps it on this device; it never syncs.
public struct RemovalState: Codable, Equatable, Sendable {
    public struct Seen: Codable, Equatable, Sendable {
        /// When the settings say the account was removed.
        public var removedAt: Date
        /// A hash of the link key this device holds for the account. Nil
        /// when it holds none, and once the removal is finished here.
        public var key: String?
        /// From when this device may finish the removal with `key`.
        public var finishFrom: Date
    }

    public var seen: [GitHubUserID: Seen] = [:]

    public init() {}
}

extension AccountRemoval {
    /// How long a key that came after this device first saw the removal
    /// waits before finishing it: it may be the key of linking the account
    /// again, whose settings haven't arrived here yet. Also how long to
    /// wait after the Worker said the account was linked again.
    public static let laterKeyWait: TimeInterval = 24 * 60 * 60

    public enum Finish: Equatable, Sendable {
        /// The Worker no longer knows the account, and the key and token
        /// here are gone.
        case finished
        /// The Worker kept the account, which was linked again after the
        /// removal, and nothing here changed. Asked again after
        /// `laterKeyWait`, unless the settings that say so arrive first.
        case linkedAgain
        /// No answer, or another refusal: tried again at the next pass.
        case failed(RegistrationFailure)
    }

    /// Finishes on the Worker each removal that reached this device through
    /// iCloud from one with no key for the account (#389), so every copy of
    /// its key stops working, then deletes the key and this device's token.
    /// `badLinkKey` or `notFound` means another device finished it first.
    ///
    /// Only while the account is still removed. A key held when this device
    /// first saw the removal finishes it at once; one that came later waits
    /// `laterKeyWait`, for the settings of linking the account again to
    /// arrive if that is where it came from. The Worker is told when the
    /// removal was made and refuses if the account was linked again since,
    /// which this device's settings may not say yet (#419).
    ///
    /// The caller keeps `state`, and should keep what `see(_:now:)` makes of
    /// it before calling this, so a pass cut short during the Worker call
    /// doesn't forget which keys came later.
    @discardableResult
    public func finish(state: inout RemovalState, now: Date) async -> [GitHubUserID: Finish] {
        guard let held = see(&state, now: now) else { return [:] }
        var outcomes: [GitHubUserID: Finish] = [:]
        for (account, seen) in state.seen.sorted(by: { $0.key < $1.key }) where now >= seen.finishFrom {
            // `seen.key` is the hash of the key held now, or nil once finished.
            guard seen.key != nil, let key = held[account], stillRemoved(account, at: seen.removedAt) else { continue }
            do {
                try await remove(account, key, seen.removedAt)
            } catch let error where Self.isGone(error) {
                // Another device finished it first.
            } catch let error where (error as? WorkerError)?.code == .conflict {
                // The key and token here are the linked account's now.
                state.seen[account]?.finishFrom = now.addingTimeInterval(Self.laterKeyWait)
                outcomes[account] = .linkedAgain
                continue
            } catch {
                outcomes[account] = .failed(RegistrationFailure(error))
                continue
            }
            state.seen[account]?.key = nil
            // Only the key just used, and only while the account is still
            // removed: linking it again meanwhile, here or through iCloud,
            // keeps its new key and token.
            if (try? keys.key(for: account)) == key, stillRemoved(account, at: seen.removedAt) {
                try? keys.delete(for: account)
                try? tokens.delete(for: account)
            }
            outcomes[account] = .finished
        }
        return outcomes
    }

    /// Brings `state` up to date with the settings and the keys here, and
    /// returns the keys. Nil when nothing is removed (the keychain isn't
    /// read then), or the store or the keychain can't be read.
    @discardableResult
    public func see(_ state: inout RemovalState, now: Date) -> [GitHubUserID: LinkKey]? {
        guard let settings = try? store.read(.settings) else { return nil }
        guard settings.accounts.contains(where: { $0.removedAt != nil }) else {
            state = RemovalState()
            return nil
        }
        guard let held = try? keys.allKeys() else { return nil }
        state = Self.seen(settings, keys: held, before: state, now: now)
        return held
    }

    /// Whether the settings, read again now, still mark `account` removed
    /// at `removedAt`.
    private func stillRemoved(_ account: GitHubUserID, at removedAt: Date) -> Bool {
        guard let settings = try? store.read(.settings) else { return false }
        return Self.removedAt(account, in: settings) == removedAt
    }

    /// When `account` was removed, if the settings mark it removed now.
    static func removedAt(_ account: GitHubUserID, in settings: UserSettings) -> Date? {
        settings.accounts.first { $0.id == account }?.removedAt
    }

    /// The removals in `settings` and the key held here for each. A removal
    /// seen for the first time may be finished at once with the key held
    /// now; a key that changed since waits `laterKeyWait`. An account linked
    /// again drops out, so removing it again counts as new. A removal whose
    /// time moved without this device seeing it linked in between (two
    /// devices' removals merging) is the same removal.
    static func seen(_ settings: UserSettings, keys: [GitHubUserID: LinkKey], before: RemovalState,
                     now: Date) -> RemovalState {
        var state = RemovalState()
        for account in settings.accounts {
            guard let removedAt = account.removedAt else { continue }
            let key = keys[account.id].map(hash)
            let known = before.seen[account.id]
            if var known, known.key == key {
                known.removedAt = removedAt
                state.seen[account.id] = known
            } else {
                let finishFrom = known == nil ? now : now.addingTimeInterval(laterKeyWait)
                state.seen[account.id] = RemovalState.Seen(removedAt: removedAt, key: key, finishFrom: finishFrom)
            }
        }
        return state
    }

    /// Identifies a key without keeping it.
    static func hash(_ key: LinkKey) -> String {
        SHA256.hash(data: Data(key.rawValue.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
