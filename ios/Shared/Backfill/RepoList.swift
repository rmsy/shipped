// RepoList.swift
import Foundation

/// The orgs and repos the App reaches for the linked accounts, read from
/// GitHub and kept in the synced `RepoCatalog` with when it was read, so
/// every device shows the same list (#119's filter screens).
///
/// Read when the filter screens open and about daily, on a device that
/// holds a token for every linked account. The list is written only when
/// all of them were read, so a device that can read one account never
/// drops another's repos. A device that can't changes nothing and says
/// which accounts it lacks, so the Repos screen can offer "Reauthorize
/// GitHub".
public enum RepoList {
    /// How old the list may get before the daily run reads it again.
    public static let interval: TimeInterval = 20 * 60 * 60
    /// The most requests one read makes.
    static let maxRequests = 50

    public enum Outcome: Equatable, Sendable {
        /// Read and saved.
        case updated
        /// Not a day old yet; nothing read.
        case notDue
        /// No account is linked.
        case nothingLinked
        /// This device holds no working token for these linked accounts, so
        /// it changed nothing. Reauthorizing them here lets it read.
        case cannotUpdate(needsToken: [GitHubUserID])
        /// GitHub asked to wait until then.
        case rateLimited(until: Date)
        /// No answer.
        case offline
        /// GitHub refused, or the read took more requests than allowed.
        case failed
    }

    /// Whether the daily run should read the list again.
    public static func isDue(_ catalog: RepoCatalog, now: Date) -> Bool {
        guard let updatedAt = catalog.updatedAt, updatedAt <= now else { return true }
        return now.timeIntervalSince(updatedAt) >= interval
    }

    /// The linked accounts this device can't read the list for: those it
    /// holds no token for. Empty when it can update the list, or nothing is
    /// linked.
    public static func needsToken(access: GitHubAccess, settings: UserSettings) -> [GitHubUserID] {
        access.accounts(in: settings).missing.map(\.id)
    }

    /// Reads the list and saves it, unless `force` is off and it isn't
    /// due. Throws only when the store can't be read or written.
    public static func refresh(force: Bool, state: inout BackfillState, access: GitHubAccess, store: SharedStore,
                               now: Date) async throws -> Outcome {
        let (held, missing) = access.accounts(in: try store.read(.settings))
        guard !held.isEmpty || !missing.isEmpty else { return .nothingLinked }
        guard missing.isEmpty else { return .cannotUpdate(needsToken: missing.map(\.id)) }
        if !force, !isDue(try store.read(.repoCatalog), now: now) { return .notDue }
        if let until = state.rateLimitedUntil, until > now { return .rateLimited(until: until) }

        let history = access.history(requests: maxRequests)
        var owners: [String: RepoCatalog.Owner] = [:]
        var repos: [String: RepoCatalog.Repo] = [:]
        for account in held {
            do {
                let token = try await access.token(for: account.id)
                let reached = try await history.reachable(token: token)
                for owner in reached.owners { owners[owner.login.lowercased()] = owner }
                for repo in reached.repos {
                    repos[repo.fullName.lowercased()] = RepoCatalog.Repo(fullName: repo.fullName,
                                                                         isPrivate: repo.isPrivate)
                }
            } catch GitHubHistory.Failure.tokenStopped {
                return .cannotUpdate(needsToken: [account.id])
            } catch GitHubHistory.Failure.rateLimited(let until) {
                state.rateLimitedUntil = until
                return .rateLimited(until: until)
            } catch GitHubHistory.Failure.unreachable {
                return .offline
            } catch is GitHubHistory.Failure {
                return .failed
            }
        }
        let catalog = RepoCatalog(owners: owners.values.sorted { $0.login.lowercased() < $1.login.lowercased() },
                                  repos: repos.values.sorted { $0.fullName.lowercased() < $1.fullName.lowercased() },
                                  updatedAt: now)
        try store.update(.repoCatalog) { stored in
            // A list another device read later stays.
            guard stored.updatedAt.map({ $0 <= now }) ?? true else { return }
            let unknown = stored.unknown
            stored = catalog
            stored.unknown = unknown
        }
        return .updated
    }
}
