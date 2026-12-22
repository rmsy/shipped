// RepoListUpdate.swift
import Foundation
import Observation
import SharedKit

/// What the Repos page asks of GitHub about the repo list: to read it again
/// (#103's `RepoList`), and to open the App's page where the user picks what
/// Shipped can see. The app's is `LiveRepoListService`; on fixture data a
/// fake stands in, so previews and UI tests never open GitHub.
@MainActor
protocol RepoListService {
    func refresh() async -> RepoList.Outcome
    /// Opens the App's page on GitHub and returns once it closes.
    func chooseRepos() async
}

extension AppModel {
    /// GitHub, or a fake that lists nothing new on fixture data.
    var repoListService: RepoListService {
        #if DEBUG
        if let store = source as? FakeStore {
            return FakeRepoListService(store: store, accounts: FakeGitHubAccounts.for(self))
        }
        #endif
        return LiveRepoListService()
    }
}

struct LiveRepoListService: RepoListService {
    func refresh() async -> RepoList.Outcome { await Backfill.refreshRepoList() }

    func chooseRepos() async {
        // However it closes, the list is read again after: GitHub saves the
        // choice whether or not it sends the user back.
        _ = try? await SystemWebSignIn().open(GitHubApp.installURL(state: PKCE.randomState()),
                                              callbackScheme: GitHubApp.callbackScheme)
    }
}

/// Keeps the synced repo list up to date while the What counts screens are
/// open. The list itself reaches the screens through the store
/// (`AppSnapshot.repoCatalog`); this holds what this device can do about it.
@MainActor
@Observable
final class RepoListUpdate {
    /// The accounts to reauthorize before this device can update the list.
    private(set) var needsToken: [GitHubUserID] = []
    /// GitHub's page is open, or the list is being read after it closed.
    private(set) var isWorking = false
    /// Why reauthorizing didn't work, said as GitHub accounts says it.
    private(set) var failure: AccountsNotice?
    @ObservationIgnored private var service: RepoListService?
    @ObservationIgnored private var accounts: GitHubAccounts?

    /// Reads the list again as the screens open, once. It stays quiet when
    /// that fails: the list shows when it was last updated.
    func open(_ service: RepoListService, accounts: GitHubAccounts) async {
        guard self.service == nil else { return }
        self.service = service
        self.accounts = accounts
        await refresh()
    }

    /// Reauthorizes each account in turn, since the list is written only
    /// when every one of them can be read, then reads it. Cancelling stops
    /// there and changes nothing. `linked` names the account to sign in as.
    func reauthorize(_ linked: [LinkedAccount]) async {
        guard let accounts, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        failure = nil
        for account in needsToken {
            let login = linked.first { $0.id == account }?.login
            var outcome = await accounts.reauthorize(account)
            // Installed nowhere: only the whole connect step installs it.
            if outcome == .appNotInstalled { outcome = await accounts.connect() }
            switch outcome {
            case .connected(let entry), .alreadyLinked(let entry):
                // The whole connect step links whichever account signs in.
                guard entry.id == account else {
                    failure = .connectFailed(.otherAccount, login: login)
                    return
                }
                needsToken.removeAll { $0 == account }
            case .failed(.notLinked):
                // Removed meanwhile, as from another device.
                needsToken.removeAll { $0 == account }
            case .cancelled:
                return
            case .appNotInstalled:
                failure = .appNotInstalled
                return
            case .failed(let reason):
                failure = .connectFailed(reason, login: login)
                return
            }
        }
        await refresh()
    }

    /// Opens GitHub for the user to choose what Shipped can see, then reads
    /// the list again.
    func chooseRepos() async {
        guard let service, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        failure = nil
        await service.chooseRepos()
        await refresh()
    }

    private func refresh() async {
        guard let service else { return }
        switch await service.refresh() {
        case .updated, .nothingLinked: needsToken = []
        case .cannotUpdate(let accounts): needsToken = accounts
        case .notDue, .rateLimited, .offline, .failed: break
        }
    }
}

#if DEBUG
/// Stands in for GitHub on fixture data. While `accounts` has any to
/// reauthorize it can't update the list; once it could not, or the user
/// chose repos, the next read that can updates it.
@MainActor
final class FakeRepoListService: RepoListService {
    private let store: FakeStore
    private let accounts: FakeGitHubAccounts
    private var isDue = false

    init(store: FakeStore, accounts: FakeGitHubAccounts) {
        self.store = store
        self.accounts = accounts
    }

    func refresh() async -> RepoList.Outcome {
        guard accounts.reauthorizable.isEmpty else {
            isDue = true
            return .cannotUpdate(needsToken: accounts.reauthorizable)
        }
        guard isDue else { return .notDue }
        isDue = false
        var snapshot = store.snapshot
        snapshot.repoCatalog.updatedAt = store.now
        store.replace(snapshot)
        return .updated
    }

    func chooseRepos() async { isDue = true }
}
#endif
