// Fixture+Problems.swift
// Debug builds only. This feature's fixtures, for any screen to use; `Fixture.allCases` gathers the list.
#if DEBUG
import Foundation
import SharedKit

extension Fixture {
    /// The only account needs reconnecting.
    static let reconnectGitHub = Fixture("reconnectGitHub") { $0.reconnectGitHub() }
    /// The only account was removed.
    static let gitHubNotConnected = Fixture("gitHubNotConnected") { $0.gitHubNotConnected() }
    /// Screen Time access turned off after setup.
    static let screenTimeOff = Fixture("screenTimeOff") { $0.screenTimeOff() }
    /// The picked apps can't be read back, as on a restored phone.
    static let appsUnreadable = Fixture("appsUnreadable") { $0.appsUnreadable() }
    /// Registering this device with the Worker keeps failing.
    static let registrationFailing = Fixture("registrationFailing") { $0.registrationFailing() }

    static let problemsFixtures: [Fixture] = [
        .reconnectGitHub, .gitHubNotConnected, .screenTimeOff, .appsUnreadable,
        .registrationFailing,
    ]
}

extension FixtureBuilder {
    func reconnectGitHub() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]))
        snapshot.settings.accounts[0].state = .needsReconnect
        return snapshot
    }

    func gitHubNotConnected() -> AppSnapshot {
        var snapshot = setUp(today: 0, history: history(missed: [14]))
        snapshot.settings.accounts[0].removedAt = calendar.date(daysBeforeToday: 1, hour: 18)
        return snapshot
    }

    func screenTimeOff() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]))
        snapshot.device?.screenTimeAllowed = false
        return snapshot
    }

    func appsUnreadable() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]))
        snapshot.deviceMarkers.lastLock = LockOutcome(reason: .appsUnreadable)
        return snapshot
    }

    func registrationFailing() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]))
        snapshot.deviceMarkers.registrationError = .githubUnreachable
        return snapshot
    }
}
#endif
