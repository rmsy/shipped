// Fixture+Recap.swift
// Debug builds only. This feature's fixtures, for any screen to use; `Fixture.allCases` gathers the list.
#if DEBUG
import Foundation
import SharedKit

extension Fixture {
    /// A goal of 1, met by one commit that came through the Worker's log,
    /// so it has no message. The recap not seen yet.
    static let goalMetOneCommit = Fixture("goalMetOneCommit") { $0.goalMetOneCommit() }
    /// 30 commits today in three repos, the goal met at 9:32 AM, about two
    /// hours earlier than usual. The recap not seen yet.
    static let goalMetThirty = Fixture("goalMetThirty") { $0.goalMetThirty() }
    /// Set up this morning, a goal of 3 met, no history: the short recap.
    static let goalMetFirstDay = Fixture("goalMetFirstDay") { $0.goalMetFirstDay() }
    /// 5 of 5 today, the recap already seen on another device.
    static let goalMetSeen = Fixture("goalMetSeen") { $0.goalMetSeen() }

    static let recapFixtures: [Fixture] = [
        .goalMetOneCommit, .goalMetThirty, .goalMetFirstDay, .goalMetSeen,
    ]
}

extension FixtureBuilder {
    func goalMetOneCommit() -> AppSnapshot {
        var snapshot = setUp(goal: 1, today: 1, history: history(missed: [14]))
        let today = snapshot.days.count - 1
        snapshot.days[today].commits[0].messageLine = nil
        snapshot.days[today].goalMetAt = snapshot.days[today].commits[0].receivedAt
        return snapshot
    }

    func goalMetThirty() -> AppSnapshot {
        var snapshot = setUp(history: history(missed: [14]))
        let today = snapshot.days.count - 1
        let commits = commits(daysBeforeToday: 0, count: 18, account: Self.mona, spacing: 8)
            + commits(daysBeforeToday: 0, count: 8, account: Self.mona, repo: "mona/dotfiles", from: 18,
                      spacing: 8)
            + commits(daysBeforeToday: 0, count: 4, account: Self.mona, repo: "mona/site", from: 26, spacing: 8)
        snapshot.days[today].commits = commits.sorted { $0.id < $1.id }
        snapshot.days[today].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 9, minute: 32)
        return snapshot
    }

    func goalMetFirstDay() -> AppSnapshot {
        var snapshot = setUp(goal: 3, today: 3)
        snapshot.settings.goal = Stamped(3, changedAt: calendar.date(daysBeforeToday: 0, hour: 9))
        let today = snapshot.days.count - 1
        snapshot.days[today].goalMetAt = snapshot.days[today].commits[2].receivedAt
        return snapshot
    }

    func goalMetSeen() -> AppSnapshot {
        var snapshot = setUp(today: 5, history: history(missed: [14]))
        let today = snapshot.days.count - 1
        snapshot.days[today].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 13, minute: 40)
        snapshot.days[today].recapSeenAt = calendar.date(daysBeforeToday: 0, hour: 13, minute: 45)
        return snapshot
    }
}
#endif
