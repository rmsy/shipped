// GitHubAccess.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// This device's way to GitHub for `Baseline`, `GapFill` and `RepoList`:
/// the linked accounts it holds a GitHub token for, and each one's token,
/// renewed through the Worker when it is close to expiring. A device gets a
/// token by connecting or reauthorizing (#102); one without any reads
/// nothing from GitHub.
struct GitHubAccess: Sendable {
    let heldAccounts: @Sendable () throws -> Set<GitHubUserID>
    let accessToken: @Sendable (GitHubUserID) async throws -> String
    let transport: GitHubHistory.Transport
    let now: @Sendable () -> Date

    /// This device's tokens, each renewed through `client`'s Worker.
    init(client: WorkerClient) {
        let tokens = GitHubTokenStore()
        self.init(heldAccounts: { try tokens.accounts() }, accessToken: { account in
            try await tokens.manager(for: account, client: client).currentAccessToken()
        }, now: { Date() }, transport: { try await URLSession.shared.data(for: $0) })
    }

    init(heldAccounts: @escaping @Sendable () throws -> Set<GitHubUserID>,
         accessToken: @escaping @Sendable (GitHubUserID) async throws -> String,
         now: @escaping @Sendable () -> Date, transport: @escaping GitHubHistory.Transport) {
        self.heldAccounts = heldAccounts
        self.accessToken = accessToken
        self.now = now
        self.transport = transport
    }

    /// A reader for one run, allowed `requests` requests in all.
    func history(requests: Int) -> GitHubHistory {
        GitHubHistory(budget: RequestBudget(requests), now: now, transport: transport)
    }

    /// The linked accounts, in the settings' order, split by whether this
    /// device holds a token for them. A keychain that can't be read holds
    /// none.
    func accounts(in settings: UserSettings) -> (held: [LinkedAccount], missing: [LinkedAccount]) {
        let held = (try? heldAccounts()) ?? []
        let linked = LinkedAccounts.linked(settings)
        return (linked.filter { held.contains($0.id) }, linked.filter { !held.contains($0.id) })
    }

    /// `account`'s access token. Throws `tokenStopped` when GitHub no
    /// longer accepts it, and `unreachable` when renewing it got no answer.
    ///
    /// A refusal is asked once more: another renewal in this process (the
    /// account refresh, or another run) may have just replaced the token,
    /// and GitHub refuses a refresh token used twice. The second ask reads
    /// the token it saved.
    func token(for account: GitHubUserID) async throws -> String {
        do {
            return try await accessToken(account)
        } catch is CancellationError {
            throw CancellationError()
        } catch where AccountRefresh.stopsTheToken(error) {
            do {
                return try await accessToken(account)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw Self.failure(error)
            }
        } catch {
            throw Self.failure(error)
        }
    }

    private static func failure(_ error: Error) -> GitHubHistory.Failure {
        AccountRefresh.stopsTheToken(error) ? .tokenStopped : .unreachable
    }
}
