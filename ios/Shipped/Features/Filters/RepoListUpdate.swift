// RepoListUpdate.swift
import Foundation
import Observation
import SharedKit

/// What the Repos page asks of GitHub: the list read again (#103's
/// `RepoList`), Reauthorize (#102), and the App's page where the user picks
/// what Shipped can see. The app's is `LiveRepoListService`; on fixture data
/// a fake stands in, so previews and UI tests never open GitHub.
@MainActor
protocol RepoListService {
    /// The linked accounts this device can't read, so can't update the list.
    func needsToken() -> [GitHubUserID]
    func refresh() async -> RepoList.Outcome
    /// Signs in again as an account already linked.
    func reauthorize(_ account: GitHubUserID) async -> GitHubConnect.Outcome
    /// The whole connect step, which also installs the App.
    func connect() async -> GitHubConnect.Outcome
    /// Opens the App's page on GitHub and returns once it closes.
    func chooseRepos() async
}

extension AppModel {
    /// GitHub, or a fake that lists nothing new on fixture data.
    var repoListService: RepoListService {
        #if DEBUG
        if let store = source as? FakeStore { return FakeRepoListService(store: store) }
        #endif
        return LiveRepoListService()
    }
}

@MainActor
struct LiveRepoListService: RepoListService {
    func needsToken() -> [GitHubUserID] { Backfill.repoListNeedsToken() }

    func refresh() async -> RepoList.Outcome { await Backfill.refreshRepoList() }

    func reauthorize(_ account: GitHubUserID) async -> GitHubConnect.Outcome {
        await LiveGitHubAccounts.shared.reauthorize(account)
    }

    func connect() async -> GitHubConnect.Outcome { await LiveGitHubAccounts.shared.connect() }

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

    /// Reads the list again as the screens open, once. It stays quiet when
    /// that fails: the list shows when it was last updated.
    func open(_ service: RepoListService) async {
        guard self.service == nil else { return }
        self.service = service
        needsToken = service.needsToken()
        await refresh()
    }

    /// Reauthorizes each account in turn, since the list is written only
    /// when every one of them can be read, then reads it. Cancelling stops
    /// there and changes nothing. `linked` names the account to sign in as.
    func reauthorize(_ linked: [LinkedAccount]) async {
        guard let service, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        failure = nil
        for account in needsToken {
            var outcome = await service.reauthorize(account)
            // Installed nowhere: only the whole connect step installs it.
            if outcome == .appNotInstalled { outcome = await service.connect() }
            switch outcome {
            case .connected, .alreadyLinked:
                needsToken.removeAll { $0 == account }
            case .cancelled:
                return
            case .appNotInstalled:
                failure = .appNotInstalled
                return
            case .failed(let reason):
                failure = .connectFailed(reason, login: linked.first { $0.id == account }?.login)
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
/// Stands in for GitHub on fixture data. With accounts `missing` a token it
/// can't update the list until each is reauthorized; then it updates it now.
/// `answers` are what reauthorizing says first, in order, before it works.
@MainActor
final class FakeRepoListService: RepoListService {
    private let store: FakeStore
    private var missing: [GitHubUserID]
    private var answers: [GitHubConnect.Outcome]
    private var isDue = false

    init(store: FakeStore, missing: [GitHubUserID] = [], answers: [GitHubConnect.Outcome] = []) {
        self.store = store
        self.missing = missing
        self.answers = answers
    }

    func needsToken() -> [GitHubUserID] { missing }

    func refresh() async -> RepoList.Outcome {
        guard missing.isEmpty else { return .cannotUpdate(needsToken: missing) }
        guard isDue else { return .notDue }
        isDue = false
        var snapshot = store.snapshot
        snapshot.repoCatalog.updatedAt = store.now
        store.replace(snapshot)
        return .updated
    }

    func reauthorize(_ account: GitHubUserID) async -> GitHubConnect.Outcome {
        if !answers.isEmpty { return answers.removeFirst() }
        guard let linked = LinkedAccounts.entry(account, in: store.snapshot.settings) else {
            return .failed(.notLinked)
        }
        missing.removeAll { $0 == account }
        isDue = true
        return .connected(linked)
    }

    func connect() async -> GitHubConnect.Outcome {
        guard let account = missing.first else { return .cancelled }
        return await reauthorize(account)
    }

    func chooseRepos() async { isDue = true }
}
#endif
