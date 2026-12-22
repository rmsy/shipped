// Fixture+Shell.swift
// Debug builds only. The fixtures from before each feature kept its own: a new one
// goes with the feature whose ticket adds it, never here; `Fixture.allCases` gathers the list.
#if DEBUG
import Foundation
import SharedKit

extension Fixture {
    /// A new install: nothing set up, no data. Onboarding.
    static let notSetUp = Fixture("notSetUp") { $0.notSetUp() }
    /// Set up this morning, nothing shipped yet, no history.
    static let firstDay = Fixture("firstDay") { $0.firstDay() }
    /// 3 of 5 commits today, a 13-day streak.
    static let threeOfFive = Fixture("threeOfFive") { $0.threeOfFive() }
    /// 5 of 5 today, the recap not seen yet.
    static let goalMet = Fixture("goalMet") { $0.goalMet() }
    /// 7 of 5 today: past the goal, still counting.
    static let sevenOfFive = Fixture("sevenOfFive") { $0.sevenOfFive() }
    /// 3 of 5 today, and every day since January 1 on record: a 9-day
    /// streak, a best of 31 and 1,470 commits this year.
    static let yearOfHistory = Fixture("yearOfHistory") { $0.yearOfHistory() }
    /// Thursday isn't a counting day.
    static let dayOff = Fixture("dayOff") { $0.dayOff() }
    /// Yesterday missed the goal; the end of the streak not seen yet.
    static let streakEnded = Fixture("streakEnded") { $0.streakEnded() }
    /// Two linked accounts, today's commits from both. Two of the 14 repos
    /// are switched off.
    static let twoAccounts = Fixture("twoAccounts") { $0.twoAccounts() }
    /// Set up two days ago: two days of history, one missed, and today.
    static let threeDays = Fixture("threeDays") { $0.threeDays() }

    static let shellFixtures: [Fixture] = [
        .notSetUp, .firstDay, .threeOfFive, .goalMet, .sevenOfFive, .yearOfHistory, .dayOff,
        .streakEnded, .twoAccounts, .threeDays,
    ]
}

extension FixtureBuilder {
    func notSetUp() -> AppSnapshot {
        var snapshot = AppSnapshot.empty
        snapshot.device = DeviceSetup(deviceID: Self.thisDevice)
        return snapshot
    }

    func firstDay() -> AppSnapshot {
        var snapshot = setUp(goal: 3)
        snapshot.settings.goal = Stamped(3, changedAt: calendar.date(daysBeforeToday: 0, hour: 9))
        return snapshot
    }

    func threeOfFive() -> AppSnapshot {
        return setUp(today: 3, history: history(missed: [14]))
    }

    func goalMet() -> AppSnapshot {
        var snapshot = setUp(today: 5, history: history(missed: [14]))
        snapshot.days[snapshot.days.count - 1].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 13, minute: 40)
        return snapshot
    }

    func sevenOfFive() -> AppSnapshot {
        var snapshot = setUp(today: 7, history: history(missed: [14]))
        snapshot.days[snapshot.days.count - 1].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 11, minute: 40)
        return snapshot
    }

    func yearOfHistory() -> AppSnapshot {
        return setUp(today: 3, history: history(missed: [14, 58, 104, 148, 192, 237, 281, 325], days: 350))
    }

    func dayOff() -> AppSnapshot {
        var snapshot = setUp(today: 0, history: history(missed: [14]))
        snapshot.settings.countingDays = Stamped(
            CountingDays([.monday, .tuesday, .wednesday, .friday]) ?? .weekdays,
            changedAt: calendar.date(daysBeforeToday: 30, hour: 9)
        )
        return snapshot
    }

    func streakEnded() -> AppSnapshot {
        return setUp(today: 0, history: history(missed: [1]))
    }

    func twoAccounts() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]))
        snapshot.settings.accounts.append(account(Self.monaAtWork, "mona-at-acme"))
        let switched = calendar.date(daysBeforeToday: 30, hour: 9)
        for repo in ["mona/old-blog", "acme/legacy-portal"] {
            snapshot.settings.repoSwitches[repo] = Stamped(false, changedAt: switched)
        }
        let today = snapshot.days.count - 1
        snapshot.days[today].commits = commits(daysBeforeToday: 0, count: 2, account: Self.mona)
            + commits(daysBeforeToday: 0, count: 2, account: Self.monaAtWork, repo: "acme/web", from: 2)
        return snapshot
    }

    func threeDays() -> AppSnapshot {
        return setUp(today: 1, history: history(missed: [1], days: 2))
    }
}
#endif
