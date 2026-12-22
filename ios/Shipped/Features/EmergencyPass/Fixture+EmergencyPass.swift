// Fixture+EmergencyPass.swift
// Debug builds only. This feature's fixtures, for any screen to use; `Fixture.allCases` gathers the list.
#if DEBUG
import Foundation
import SharedKit

extension Fixture {
    /// The emergency pass started 20 minutes ago.
    static let passRunning = Fixture("passRunning") { $0.passRunning() }
    /// This week's emergency pass was used on Tuesday at 3:12 PM.
    static let passUsed = Fixture("passUsed") { $0.passUsed() }

    static let emergencyPassFixtures: [Fixture] = [
        .passRunning, .passUsed,
    ]
}

extension FixtureBuilder {
    func passRunning() -> AppSnapshot {
        var snapshot = setUp(today: 1, history: history(missed: [14]))
        let started = now.addingTimeInterval(-20 * 60)
        snapshot.passUses = [PassUse(
            week: calendar.day(daysBeforeToday: 3),
            startedAt: started,
            endsAt: started.addingTimeInterval(60 * 60),
            usedOn: Self.thisDevice
        )]
        return snapshot
    }

    func passUsed() -> AppSnapshot {
        var snapshot = setUp(today: 1, history: history(missed: [14]))
        let started = calendar.date(daysBeforeToday: 2, hour: 15, minute: 12)
        snapshot.passUses = [PassUse(
            week: calendar.day(daysBeforeToday: 3),
            startedAt: started,
            endsAt: started.addingTimeInterval(PassRules.duration),
            usedOn: Self.thisDevice
        )]
        return snapshot
    }
}
#endif
