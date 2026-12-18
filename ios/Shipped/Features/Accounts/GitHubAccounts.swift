// GitHubAccounts.swift
import Observation
import SharedKit
import SwiftUI

/// What GitHub accounts asks of the connect step (#102): connect, reauthorize
/// and remove, and which accounts this device can reauthorize. The app's is
/// `LiveGitHubAccounts`; a fixture's is `FakeGitHubAccounts`, so previews, UI
/// tests and the scene launcher never open GitHub or call the Worker.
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
/// account no fixture has), then says it is already linked; reconnecting
/// works for the account asked for; reauthorizing takes the account off
/// `reauthorizable`; removing marks it removed. `failingFirst` answers the
/// first connects or reauthorizes, in order, before those succeed.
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
        guard let model else { return .failed(.notSaved) }
        let settings = model.settings
        // Reconnecting: GitHub vouches for the account that needed it.
        let account = LinkedAccounts.linked(settings).first { $0.state == .needsReconnect }
            .map { WireAccount(id: $0.id, login: $0.login, state: .active) } ?? Self.added
        if let entry = LinkedAccounts.entry(account.id, in: settings), entry.state == .active {
            return .alreadyLinked(entry)
        }
        var entry: LinkedAccount?
        guard saveSettings({
            entry = LinkedAccounts.connected(account, by: model.device?.deviceID ?? UUID(), at: model.now, in: &$0)
        }), let entry else { return .failed(.notSaved) }
        return .connected(entry)
    }

    func reauthorize(_ account: GitHubUserID) async -> GitHubConnect.Outcome {
        if !failingFirst.isEmpty { return failingFirst.removeFirst() }
        guard let model, let entry = LinkedAccounts.entry(account, in: model.settings) else {
            return .failed(.notLinked)
        }
        reauthorizable.removeAll { $0 == account }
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

/// GitHub accounts on a fixture, with the accounts service starting from
/// another state: an account to reauthorize, or failures to show. Kept in
/// state, so the fake's answers stay while the scene runs.
struct AccountsScene: View {
    enum Start {
        /// The fixture's second account's key hasn't arrived here.
        case reauthorize
        /// The first add is offline, then it works.
        case connectFails
        /// The first removal gets no answer, then it works.
        case removeFails
    }

    let start: Start

    init(_ start: Start) {
        self.start = start
    }

    @Environment(AppModel.self) private var model
    @State private var fake: FakeGitHubAccounts?

    var body: some View {
        Group {
            if let fake {
                AccountsScreen().environment(\.gitHubAccounts, fake)
            } else {
                Color.clear
            }
        }
        .onAppear {
            guard fake == nil else { return }
            switch start {
            case .reauthorize:
                fake = FakeGitHubAccounts(model: model, reauthorizable: model.accounts.dropFirst().map(\.id))
            case .connectFails:
                fake = FakeGitHubAccounts(model: model, failingFirst: [.failed(.offline)])
            case .removeFails:
                fake = FakeGitHubAccounts(model: model, removalsFailing: 1)
            }
        }
    }
}
#endif
