// AccountsScene.swift
#if DEBUG
import SharedKit
import SwiftUI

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
