// LockDecisionTests.swift
import XCTest
@testable import SharedKit

final class LockDecisionTests: XCTestCase {
    /// Wednesday, December 16, 2026, at noon in Chicago.
    private let noon = "2026-12-16T18:00:00Z"
    /// When December 16 ends in Chicago.
    private let dayEnd = "2026-12-17T10:00:00Z"

    private func decide(now: String? = nil, settings: UserSettings? = nil, device: DeviceSetup = Lock.device(),
                        appsReadable: Bool = true, today: DayRecord? = nil,
                        subscription: SubscriptionState?? = nil, passUses: [PassUse] = [],
                        timeZone: TimeZone? = nil, setupFinished: Bool = true) throws -> LockOutcome {
        try LockDecision.decide(LockInput(
            now: try Counting.time(now ?? noon), timeZone: try timeZone ?? Counting.chicago(), device: device,
            appsReadable: appsReadable, settings: try settings ?? Lock.settings(), today: today,
            subscription: try subscription ?? Lock.active(), passUses: passUses
        ), setupFinished: setupFinished)
    }

    private func outcome(_ reason: LockReason, until: String? = nil) throws -> LockOutcome {
        LockOutcome(reason: reason, until: try until.map { try Counting.time($0) })
    }

    // MARK: Each row

    func testNotSetUpWithoutPicks() throws {
        XCTAssertEqual(try decide(device: Lock.device(picks: nil)), try outcome(.notSetUp))
        XCTAssertEqual(try decide(device: Lock.device(screenTimeAllowed: false, picks: nil)), try outcome(.notSetUp))
    }

    func testNotSetUpUntilOnboardingFinishes() throws {
        XCTAssertEqual(try decide(setupFinished: false), try outcome(.notSetUp))
        let expired = SubscriptionState(status: .expired, checkedAt: try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertEqual(try decide(subscription: expired, setupFinished: false), try outcome(.notSetUp))
    }

    func testNotSetUpWithNoLinkedAccount() throws {
        XCTAssertEqual(try decide(settings: Lock.settings(accounts: [])), try outcome(.notSetUp))
        let removed = try Counting.account(Counting.isaac, removedAt: Counting.time("2026-12-10T00:00:00Z"))
        XCTAssertEqual(try decide(settings: Lock.settings(accounts: [removed])), try outcome(.notSetUp))
    }

    func testScreenTimeOff() throws {
        XCTAssertEqual(try decide(device: Lock.device(screenTimeAllowed: false)), try outcome(.screenTimeOff))
    }

    func testPicksUnreadable() throws {
        XCTAssertEqual(try decide(appsReadable: false), try outcome(.appsUnreadable))
    }

    func testSubscriptionEnded() throws {
        let expired = SubscriptionState(status: .expired, expiresAt: try Counting.time("2026-12-01T00:00:00Z"),
                                        checkedAt: try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertEqual(try decide(subscription: expired), try outcome(.subscriptionEnded))
    }

    func testDayOff() throws {
        let weekend = try Lock.settings(countingDays: [.monday, .tuesday, .thursday, .friday])
        XCTAssertEqual(try decide(settings: weekend), try outcome(.dayOff, until: dayEnd))
    }

    func testPassRunningUntilItsEnd() throws {
        let pass = try Lock.pass(from: "2026-12-16T17:30:00Z")
        XCTAssertEqual(try decide(passUses: [pass]), try outcome(.passRunning, until: "2026-12-16T18:30:00Z"))
    }

    func testPassBeforeOrAfterIsNotRunning() throws {
        let earlier = try Lock.pass(from: "2026-12-16T16:00:00Z")
        let later = try Lock.pass(from: "2026-12-16T19:00:00Z")
        XCTAssertEqual(try decide(passUses: [earlier]), try outcome(.goalNotMet, until: dayEnd))
        XCTAssertEqual(try decide(passUses: [later]), try outcome(.goalNotMet, until: dayEnd))
        // It ends on the dot.
        let endsNow = try Lock.pass(from: "2026-12-16T17:00:00Z")
        XCTAssertEqual(try decide(passUses: [endsNow]), try outcome(.goalNotMet, until: dayEnd))
    }

    func testTwoUsesInOneWeekRunForTheEarlierOnesHour() throws {
        // Two devices used the pass offline, 15 minutes apart: the apps
        // lock when the earlier use ends, not the later.
        let phone = try Lock.pass(from: "2026-12-16T17:30:00Z", on: UUID())
        let pad = try Lock.pass(from: "2026-12-16T17:45:00Z", on: UUID())
        let running = try outcome(.passRunning, until: "2026-12-16T18:30:00Z")
        XCTAssertEqual(try decide(passUses: [phone, pad]), running)
        XCTAssertEqual(try decide(passUses: [pad, phone]), running)
        XCTAssertEqual(try decide(now: "2026-12-16T18:30:00Z", passUses: [phone, pad]),
                       try outcome(.goalNotMet, until: dayEnd))
    }

    func testALaterUseInTheSameWeekDoesNotRun() throws {
        // The week's pass was used and ended; a second use that week, from
        // a device that hadn't heard of the first, doesn't open the apps.
        let first = try Lock.pass(from: "2026-12-15T12:00:00Z")
        let second = try Lock.pass(from: "2026-12-16T17:30:00Z")
        XCTAssertEqual(try decide(passUses: [first, second]), try outcome(.goalNotMet, until: dayEnd))
    }

    func testUsesEitherSideOfMondaysResetRunToTheLaterEnd() throws {
        // Monday, December 21: the week turns at 10:00 UTC. Last week's
        // pass runs past it, and this week's starts before it ends; both
        // count, so the later end holds.
        let lastWeek = try Lock.pass(from: "2026-12-21T09:45:00Z")
        let thisWeek = try Lock.pass(from: "2026-12-21T10:10:00Z", week: "2026-12-21")
        XCTAssertEqual(try decide(now: "2026-12-21T10:15:00Z", passUses: [lastWeek, thisWeek]),
                       try outcome(.passRunning, until: "2026-12-21T11:10:00Z"))
    }

    func testGoalMet() throws {
        let today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        XCTAssertEqual(try decide(today: today), try outcome(.goalMet, until: dayEnd))
    }

    func testOtherwiseLocked() throws {
        let today = try Lock.record("2026-12-16", commits: 1, at: "2026-12-16T15:00:00Z")
        XCTAssertEqual(try decide(today: today), try outcome(.goalNotMet, until: dayEnd))
        XCTAssertEqual(try decide(today: nil), try outcome(.goalNotMet, until: dayEnd))
    }

    func testEveryAccountNeedingReconnectIsLockedWithItsOwnReason() throws {
        let broken = try Counting.account(Counting.isaac, state: .needsReconnect)
        let alsoBroken = try Counting.account(Counting.work, state: .needsReconnect)
        let outcome = try decide(settings: Lock.settings(accounts: [broken, alsoBroken]))
        XCTAssertEqual(outcome, try self.outcome(.reconnect, until: dayEnd))
        XCTAssertTrue(outcome.isLocked)
    }

    func testTheAppInstalledForNoAccountIsNotSetUp() throws {
        let nowhere = try Counting.account(Counting.isaac, state: .appNotInstalled)
        let alsoNowhere = try Counting.account(Counting.work, state: .appNotInstalled)
        let outcome = try decide(settings: Lock.settings(accounts: [nowhere, alsoNowhere]))
        XCTAssertEqual(outcome, try self.outcome(.notSetUp))
        XCTAssertFalse(outcome.isLocked)
    }

    func testAnAccountInstalledNowhereBesideOneNeedingReconnectIsLockedToReconnect() throws {
        let nowhere = try Counting.account(Counting.isaac, state: .appNotInstalled)
        let broken = try Counting.account(Counting.work, state: .needsReconnect)
        XCTAssertEqual(try decide(settings: Lock.settings(accounts: [nowhere, broken])),
                       try outcome(.reconnect, until: dayEnd))
    }

    func testAnAccountInstalledNowhereBesideAWorkingOneIsAnOrdinaryLock() throws {
        let nowhere = try Counting.account(Counting.isaac, state: .appNotInstalled)
        let working = try Counting.account(Counting.work)
        XCTAssertEqual(try decide(settings: Lock.settings(accounts: [nowhere, working])),
                       try outcome(.goalNotMet, until: dayEnd))
    }

    func testOneWorkingAccountIsAnOrdinaryLock() throws {
        let broken = try Counting.account(Counting.isaac, state: .needsReconnect)
        let working = try Counting.account(Counting.work)
        XCTAssertEqual(try decide(settings: Lock.settings(accounts: [broken, working])),
                       try outcome(.goalNotMet, until: dayEnd))
    }

    func testReconnectStillUnlocksForTheGoal() throws {
        // Commits counted before GitHub cut the link still meet the goal.
        let broken = try Counting.account(Counting.isaac, state: .needsReconnect)
        let today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        XCTAssertEqual(try decide(settings: Lock.settings(accounts: [broken]), today: today),
                       try outcome(.goalMet, until: dayEnd))
    }

    // MARK: Two at once: the earlier row wins

    func testDayOffWithAPassRunning() throws {
        let weekend = try Lock.settings(countingDays: [.monday])
        let pass = try Lock.pass(from: "2026-12-16T17:30:00Z")
        XCTAssertEqual(try decide(settings: weekend, passUses: [pass]), try outcome(.dayOff, until: dayEnd))
    }

    func testGoalMetWithTheSubscriptionEnded() throws {
        let today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        let expired = SubscriptionState(status: .expired, checkedAt: try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertEqual(try decide(today: today, subscription: expired), try outcome(.subscriptionEnded))
    }

    func testPassRunningWithTheGoalMet() throws {
        let today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        let pass = try Lock.pass(from: "2026-12-16T17:30:00Z")
        XCTAssertEqual(try decide(today: today, passUses: [pass]),
                       try outcome(.passRunning, until: "2026-12-16T18:30:00Z"))
    }

    func testNotSetUpWithTheSubscriptionEnded() throws {
        let expired = SubscriptionState(status: .expired, checkedAt: try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertEqual(try decide(device: Lock.device(picks: nil), subscription: expired), try outcome(.notSetUp))
    }

    func testScreenTimeOffBeforeUnreadablePicks() throws {
        XCTAssertEqual(try decide(device: Lock.device(screenTimeAllowed: false), appsReadable: false),
                       try outcome(.screenTimeOff))
    }

    func testSubscriptionEndedOnADayOff() throws {
        let weekend = try Lock.settings(countingDays: [.monday])
        let expired = SubscriptionState(status: .expired, checkedAt: try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertEqual(try decide(settings: weekend, subscription: expired), try outcome(.subscriptionEnded))
    }

    // MARK: The goal and the day

    func testRaisingTheGoalAfterItWasMetLocksAgain() throws {
        let today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        XCTAssertEqual(try decide(settings: Lock.settings(goal: 2), today: today).reason, .goalMet)
        XCTAssertEqual(try decide(settings: Lock.settings(goal: 3), today: today), try outcome(.goalNotMet, until: dayEnd))
        // And lowering it unlocks again.
        XCTAssertEqual(try decide(settings: Lock.settings(goal: 1), today: today).reason, .goalMet)
    }

    func testARecordForAnotherDayIsIgnored() throws {
        // Yesterday met its goal; that says nothing about today.
        let yesterday = try Lock.record("2026-12-15", commits: 5, at: "2026-12-15T15:00:00Z")
        XCTAssertEqual(try decide(today: yesterday), try outcome(.goalNotMet, until: dayEnd))
    }

    func testATimeZoneChangeThatMovesNowIntoTheNextDay() throws {
        // 9:00 UTC on the 17th is 3:00 AM in Chicago, still the 16th, where
        // the goal was met; in New York it is 4:00 AM, the 17th.
        let today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        let now = "2026-12-17T09:00:00Z"
        XCTAssertEqual(try decide(now: now, today: today), try outcome(.goalMet, until: dayEnd))
        XCTAssertEqual(try decide(now: now, today: today, timeZone: Counting.zone("America/New_York")),
                       try outcome(.goalNotMet, until: "2026-12-18T09:00:00Z"))
    }

    func testTodayIsOpenEvenIfItsRecordWasClosed() throws {
        // A move west took the phone back into a day another zone already
        // closed as missed. Commits pushed since still unlock it.
        var today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        today.close = DayClose(goal: 2, counted: 0, kind: .counting, closedAt: try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertEqual(try decide(today: today), try outcome(.goalMet, until: dayEnd))
    }

    func testTheDayEndsAtTheDayEnd() throws {
        // A second before 4:00 AM is still the 16th; 4:00 AM is the 17th.
        let today = try Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z")
        XCTAssertEqual(try decide(now: "2026-12-17T09:59:59Z", today: today).reason, .goalMet)
        XCTAssertEqual(try decide(now: dayEnd, today: today).reason, .goalNotMet)
    }
}
