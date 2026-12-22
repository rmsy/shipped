// GitHubAccounts.swift
// The connect step (#102) as every connect screen asks for it: Settings'
// GitHub accounts, the problem screens and onboarding's step 5 (#110). One
// seam, one fake on fixture data, and one message for each way it can fail.
import Observation
import SharedKit
import SwiftUI

/// What a screen asks of the connect step: connect, reauthorize and remove,
/// and which accounts this device can reauthorize. The app's is
/// `LiveGitHubAccounts`; a fixture's is `FakeGitHubAccounts`, so previews, UI
/// tests and the scene launcher never open GitHub or call the Worker. A
/// screen uses the environment's when a scene set one, else the model's:
/// `accountsOverride ?? model.gitHubAccounts`.
@MainActor
protocol GitHubAccounts: AnyObject, Sendable {
    /// Linked accounts whose key was refused here or hasn't arrived on this
    /// device (`PushRegistration.Status.reauthorize`).
    var reauthorizable: [GitHubUserID] { get }
    func connect() async -> GitHubConnect.Outcome
    func reauthorize(_ account: GitHubUserID) async -> GitHubConnect.Outcome
    func remove(_ account: GitHubUserID) async -> AccountRemoval.Outcome
}

extension EnvironmentValues {
    /// Stands in for the model's accounts service, for a scene that starts
    /// from another state. `nil` uses the model's.
    @Entry var gitHubAccounts: GitHubAccounts? = nil
}

extension AppModel {
    /// The connect step: a fake on fixture data, kept for the model so what
    /// it was asked stays while the scene runs.
    var gitHubAccounts: GitHubAccounts {
        #if DEBUG
        if runsOnFixture { return FakeGitHubAccounts.for(self) }
        #endif
        return LiveGitHubAccounts.shared
    }
}

/// Why connecting didn't work, as every connect screen says it. All
/// placeholders until Isaac approves them (#129). They are in the Accounts
/// catalog.
enum ConnectFailureText {
    /// What to say after `outcome`, `nil` when connecting didn't fail or the
    /// user cancelled it. `login` is as in `failed`.
    static func message(for outcome: GitHubConnect.Outcome, login: String? = nil) -> String? {
        switch outcome {
        case .connected, .alreadyLinked, .cancelled: return nil
        case .appNotInstalled: return appNotInstalled
        case .failed(let failure): return failed(failure, login: login)
        }
    }

    static var appNotInstalled: String {
        String(localized: "Install Shipped’s GitHub App on that account, then try again.", table: "Accounts",
               comment: "Connecting GitHub: the account has no installation of Shipped's GitHub App.")
    }

    /// `login` is the username of the account being reconnected or
    /// reauthorized, `nil` when connecting.
    static func failed(_ failure: GitHubConnect.Failure, login: String? = nil) -> String {
        switch failure {
        case .offline:
            return String(localized: "You’re offline. Try again once you’re connected.", table: "Accounts",
                          comment: "Connecting GitHub: it failed with no connection.")
        case .gitHubRefused:
            return String(localized: "GitHub didn’t sign you in. Try again.", table: "Accounts",
                          comment: "Connecting GitHub: GitHub refused the sign-in.")
        case .signInFailed:
            return String(localized: "Signing in didn’t finish. Try again.", table: "Accounts",
                          comment: "Connecting GitHub: the sign-in came back wrong or couldn't open.")
        case .otherAccount:
            if let login {
                return String(localized: "Sign in to GitHub as \(login), then try again.", table: "Accounts",
                              comment: "Connecting GitHub: reconnecting signed in as another account, with the username to sign in as.")
            }
            return String(localized: "Sign in to GitHub as that account, then try again.", table: "Accounts",
                          comment: "Connecting GitHub: reconnecting signed in as another account.")
        case .tryLater:
            return String(localized: "Too many tries. Try again in a few minutes.", table: "Accounts",
                          comment: "Connecting GitHub: it was refused for too many tries.")
        case .server, .notSaved:
            return String(localized: "Couldn’t connect the account. Try again.", table: "Accounts",
                          comment: "Connecting GitHub: it failed on Shipped's side or couldn't be saved here.")
        case .notLinked:
            return String(localized: "That account is no longer connected.", table: "Accounts",
                          comment: "Connecting GitHub: the account to reauthorize was removed meanwhile.")
        }
    }
}

/// `GitHubConnect` with the app's Worker client, and `PushRegistration`'s
/// accounts to reauthorize.
@MainActor
final class LiveGitHubAccounts: GitHubAccounts {
    static let shared = LiveGitHubAccounts()

    var reauthorizable: [GitHubUserID] { PushRegistration.shared.status.reauthorize }

    /// `nil` before launch set the Worker client, which it does first.
    private var step: GitHubConnect? { Ingest.client.map { GitHubConnect.live(client: $0) } }

    func connect() async -> GitHubConnect.Outcome {
        guard let step else { return .failed(.server) }
        return await step.connect()
    }

    func reauthorize(_ account: GitHubUserID) async -> GitHubConnect.Outcome {
        guard let step else { return .failed(.server) }
        return await step.reauthorize(account)
    }

    func remove(_ account: GitHubUserID) async -> AccountRemoval.Outcome {
        guard let step else { return .failed(.unreachable) }
        return await step.remove(account)
    }
}

#if DEBUG
/// Stands in for GitHub and the Worker on fixture data, writing through the
/// model as the connect step writes the store. Adding links "mona-oss" (an
/// account no fixture has), then says it is already linked; reauthorizing
/// makes the account work again, here and for GitHub; removing marks it
/// removed. `failingFirst` answers the first connects or reauthorizes, in
/// order, before those succeed.
@MainActor
@Observable
final class FakeGitHubAccounts: GitHubAccounts {
    static let added = WireAccount(id: 1003, login: "mona-oss", state: .active)

    private(set) var reauthorizable: [GitHubUserID]
    @ObservationIgnored private var failingFirst: [GitHubConnect.Outcome]
    @ObservationIgnored private var removalsFailing: Int
    @ObservationIgnored private weak var model: AppModel?

    init(model: AppModel?, reauthorizable: [GitHubUserID] = [], failingFirst: [GitHubConnect.Outcome] = [],
         removalsFailing: Int = 0) {
        self.model = model
        self.reauthorizable = reauthorizable
        self.failingFirst = failingFirst
        self.removalsFailing = removalsFailing
    }

    /// The model's fake, kept while the model is the one in use.
    static func `for`(_ model: AppModel) -> FakeGitHubAccounts {
        if let current, current.model === model { return current }
        let fake = FakeGitHubAccounts(model: model)
        current = fake
        return fake
    }

    private static var current: FakeGitHubAccounts?

    func connect() async -> GitHubConnect.Outcome {
        if !failingFirst.isEmpty { return failingFirst.removeFirst() }
        if let model, let entry = LinkedAccounts.entry(Self.added.id, in: model.settings) {
            return .alreadyLinked(entry)
        }
        return link(Self.added)
    }

    func reauthorize(_ account: GitHubUserID) async -> GitHubConnect.Outcome {
        if !failingFirst.isEmpty { return failingFirst.removeFirst() }
        guard let model, let entry = LinkedAccounts.entry(account, in: model.settings) else {
            return .failed(.notLinked)
        }
        reauthorizable.removeAll { $0 == account }
        // GitHub vouches for it again.
        return link(WireAccount(id: entry.id, login: entry.login, state: .active))
    }

    /// Records `account` as the connect step does.
    private func link(_ account: WireAccount) -> GitHubConnect.Outcome {
        guard let model else { return .failed(.notSaved) }
        var entry: LinkedAccount?
        guard saveSettings({
            entry = LinkedAccounts.connected(account, by: model.device?.deviceID ?? UUID(), at: model.now, in: &$0)
        }), let entry else { return .failed(.notSaved) }
        return .connected(entry)
    }

    func remove(_ account: GitHubUserID) async -> AccountRemoval.Outcome {
        if removalsFailing > 0 {
            removalsFailing -= 1
            return .failed(.unreachable)
        }
        guard let model, saveSettings({ LinkedAccounts.removed(account, at: model.now, in: &$0) }) else {
            return .notSaved
        }
        reauthorizable.removeAll { $0 == account }
        return .removed
    }

    /// Changes the model's settings and saves them; false if that failed.
    private func saveSettings(_ change: (inout UserSettings) -> Void) -> Bool {
        guard let model else { return false }
        var settings = model.settings
        change(&settings)
        return (try? model.save(.settings(settings))) != nil
    }
}
#endif
