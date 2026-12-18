// ProblemFixes.swift
// What the problem screens and cards ask for: GitHub's connect step (#102)
// and a registration tried again. On fixture data (previews, UI tests, the
// scene launcher) a fake stands in that changes the fixture at once, so
// each state's exit can be walked in the simulator.
import Foundation
import SharedKit

/// GitHub's connect step and the device registration, from the app's own
/// services or a fake.
@MainActor
protocol ProblemFixing {
    /// Signs in again as `account`, already linked (`GitHubConnect.reauthorize`).
    func reconnect(_ account: GitHubUserID) async -> GitHubConnect.Outcome
    /// Installs the GitHub App, signs in and links the account
    /// (`GitHubConnect.connect`).
    func connect() async -> GitHubConnect.Outcome
    /// Registers this device again now, without waiting for the next
    /// retry, and returns once it is done.
    func tryRegistrationAgain() async
}

extension AppModel {
    /// The fixes the problem screens and cards ask for: a fake on fixture
    /// data.
    var problemFixes: ProblemFixing {
        #if DEBUG
        if let store = source as? FakeStore { return FixtureProblemFixes(store: store) }
        #endif
        return LiveProblemFixes()
    }

    /// Failed registrations in a row. `PushRegistration` keeps the count in
    /// memory; on fixture data a registration error stands in for enough
    /// failures to show the card.
    var registrationFailures: Int {
        #if DEBUG
        if runsOnFixture {
            return deviceMarkers.registrationError == nil ? 0 : ProblemCards.repeatedFailures
        }
        #endif
        return PushRegistration.shared.status.failures
    }
}

/// The app's own services, with the Worker client set at launch.
@MainActor
struct LiveProblemFixes: ProblemFixing {
    func reconnect(_ account: GitHubUserID) async -> GitHubConnect.Outcome {
        guard let step else { return .failed(.server) }
        return await step.reauthorize(account)
    }

    func connect() async -> GitHubConnect.Outcome {
        guard let step else { return .failed(.server) }
        return await step.connect()
    }

    func tryRegistrationAgain() async {
        await PushRegistration.shared.tryAgain()
    }

    /// `nil` only before launch sets the client, which a screen never sees.
    private var step: GitHubConnect? {
        Ingest.client.map { GitHubConnect.live(client: $0) }
    }
}

#if DEBUG
/// Stands in on fixture data: each fix succeeds at once and changes the
/// fixture as the real one would change the store.
@MainActor
struct FixtureProblemFixes: ProblemFixing {
    let store: FakeStore

    func reconnect(_ account: GitHubUserID) async -> GitHubConnect.Outcome {
        guard let linked = LinkedAccounts.entry(account, in: store.snapshot.settings) else {
            return .failed(.notLinked)
        }
        return link(WireAccount(id: linked.id, login: linked.login, state: .active))
    }

    /// Links the fixture's first account again, or a new one.
    func connect() async -> GitHubConnect.Outcome {
        let first = store.snapshot.settings.accounts.first
        return link(WireAccount(id: first?.id ?? 1001, login: first?.login ?? "mona", state: .active))
    }

    func tryRegistrationAgain() async {
        var snapshot = store.snapshot
        snapshot.deviceMarkers.registrationError = nil
        store.replace(snapshot)
    }

    private func link(_ account: WireAccount) -> GitHubConnect.Outcome {
        var snapshot = store.snapshot
        let device = snapshot.device?.deviceID ?? UUID()
        let entry = LinkedAccounts.connected(account, by: device, at: store.now, in: &snapshot.settings)
        store.replace(snapshot)
        return .connected(entry)
    }
}
#endif
