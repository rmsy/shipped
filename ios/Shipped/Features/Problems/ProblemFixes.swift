// ProblemFixes.swift
// What the registration card asks for: a registration tried again. On
// fixture data (previews, UI tests, the scene launcher) a fake stands in
// that changes the fixture at once, so the card's exit can be walked in the
// simulator. The problem screens' connect step is `GitHubAccounts`.
import SharedKit

/// The device registration, from the app's own service or a fake.
@MainActor
protocol ProblemFixing {
    /// Registers this device again now, without waiting for the next
    /// retry, and returns once it is done.
    func tryRegistrationAgain() async
}

extension AppModel {
    /// The fix the registration card asks for: a fake on fixture data.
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

/// The app's own registration.
@MainActor
struct LiveProblemFixes: ProblemFixing {
    func tryRegistrationAgain() async {
        await PushRegistration.shared.tryAgain()
    }
}

#if DEBUG
/// Stands in on fixture data: it succeeds at once and changes the fixture as
/// the real one would change the store.
@MainActor
struct FixtureProblemFixes: ProblemFixing {
    let store: FakeStore

    func tryRegistrationAgain() async {
        var snapshot = store.snapshot
        snapshot.deviceMarkers.registrationError = nil
        store.replace(snapshot)
    }
}
#endif
