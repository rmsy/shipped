// MergeTests.swift
import XCTest
@testable import SharedKit

/// Every merge rule, each in both orders, and with three devices.
final class MergeTests: XCTestCase {
    private typealias C = Counting

    // MARK: Helpers

    /// `merge(a, b)` and `merge(b, a)` give the same result, which is
    /// returned.
    private func symmetric<T: Equatable>(_ a: T, _ b: T, _ merge: (T, T) throws -> T,
                                         file: StaticString = #filePath, line: UInt = #line) rethrows -> T {
        let ab = try merge(a, b)
        let ba = try merge(b, a)
        XCTAssertEqual(ab, ba, "merge depends on order", file: file, line: line)
        return ab
    }

    /// Three devices merging in every order end the same, and that result is
    /// returned.
    private func threeWay<T: Equatable>(_ a: T, _ b: T, _ c: T, _ merge: (T, T) throws -> T,
                                        file: StaticString = #filePath, line: UInt = #line) rethrows -> T {
        let orders = [[a, b, c], [a, c, b], [b, a, c], [b, c, a], [c, a, b], [c, b, a]]
        let results = try orders.map { order in try merge(merge(order[0], order[1]), order[2]) }
        for result in results.dropFirst() {
            XCTAssertEqual(result, results[0], "three-way merge depends on order", file: file, line: line)
        }
        // Merging an already merged version again changes nothing.
        XCTAssertEqual(try merge(results[0], a), results[0], file: file, line: line)
        return results[0]
    }

    /// `value` as a newer version of the app would write it, with a field
    /// this version doesn't know.
    private func withNewerField<T: Codable>(_ value: T) throws -> T {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(
            with: ContractCoding.modelEncoder().encode(value)) as? [String: Any])
        json["mood"] = "great"
        return try ContractCoding.decoder().decode(T.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func day(_ commits: [CommitRecord], goalMetAt: Date? = nil, recapSeenAt: Date? = nil,
                     close: DayClose? = nil) throws -> DayRecord {
        DayLedger.adding(commits, to: DayRecord(day: try C.day("2026-12-15"), goalMetAt: goalMetAt,
                                                recapSeenAt: recapSeenAt, close: close))
    }

    // MARK: Days

    func testDaysMergeAsAUnionOfCommits() throws {
        let t = try C.time("2026-12-15T15:00:00Z")
        let a = try day([C.direct(1, at: t), C.direct(2, at: t)])
        let b = try day([C.direct(2, at: t), C.direct(3, at: t)])
        let merged = try symmetric(a, b, Merge.days)
        XCTAssertEqual(merged.commits.map(\.id), try [C.id(1), C.id(2), C.id(3)])
    }

    func testDaysKeepTheHigherWeightAndNeverLowerACount() throws {
        let t = try C.time("2026-12-15T15:00:00Z")
        let a = try day([C.direct(1, at: t, weight: 1)])
        let b = try day([C.direct(1, at: t, weight: 4, isSquash: true)])
        let merged = try symmetric(a, b, Merge.days)
        XCTAssertEqual(merged.commits.map(\.weight), [4])
        let settings = try C.settings()
        let utc = try C.zone("UTC")
        for version in [a, b] {
            XCTAssertGreaterThanOrEqual(try DayProgress.counted(merged, settings: settings, timeZone: utc),
                                        try DayProgress.counted(version, settings: settings, timeZone: utc))
        }
    }

    func testDaysKeepTheEarliestMetAndRecapTimes() throws {
        let early = try C.time("2026-12-15T15:00:00Z")
        let late = try C.time("2026-12-15T18:00:00Z")
        let a = try day([C.direct(1, at: early)], goalMetAt: late, recapSeenAt: nil)
        let b = try day([C.direct(1, at: early)], goalMetAt: early, recapSeenAt: late)
        let merged = try symmetric(a, b, Merge.days)
        XCTAssertEqual(merged.goalMetAt, early)
        XCTAssertEqual(merged.recapSeenAt, late, "recap seen on any device merges as seen")
    }

    func testRecapSeenOnTwoDevicesKeepsTheEarliest() throws {
        let early = try C.time("2026-12-15T15:00:00Z")
        let late = try C.time("2026-12-15T18:00:00Z")
        let merged = try symmetric(try day([], recapSeenAt: late), try day([], recapSeenAt: early), Merge.days)
        XCTAssertEqual(merged.recapSeenAt, early)
    }

    func testAMergeThatAddsCommitsToAClosedMissedDayLeavesItMissed() throws {
        let t = try C.time("2026-12-15T15:00:00Z")
        let closedAt = try C.time("2026-12-16T10:00:00Z")
        let missed = DayClose(goal: 2, counted: 0, kind: .counting, closedAt: closedAt)
        let closed = try day([], close: missed)
        let late = try day([C.direct(1, at: t), C.direct(2, at: t)])
        let merged = try symmetric(closed, late, Merge.days)
        XCTAssertEqual(merged.commits.count, 2, "the commits are kept")
        XCTAssertEqual(merged.close, missed)
        XCTAssertEqual(merged.close?.met, false)
        XCTAssertNil(merged.goalMetAt)
    }

    /// #565: a close worked out again with commits that arrived late.
    func testAReopenedCloseWinsOverTheMissedOneOnEveryDevice() throws {
        let t = try C.time("2026-12-16T05:50:00Z")
        let basis = DayEndBasis(dayEnd: .fourAM, timeZone: "America/Chicago",
                                changedAt: try C.time("2026-12-01T00:00:00Z"))
        let missed = DayClose(goal: 2, counted: 0, kind: .counting, closedAt: try C.time("2026-12-16T10:00:00Z"),
                              countedBy: basis)
        var met = missed
        met.counted = 2
        let commits = try [C.direct(1, at: t), C.direct(2, at: t)]
        let reopened = try day(commits, goalMetAt: t, close: met)
        // The other device closed it at another moment, and may or may not
        // hold the commits yet.
        var theirs = missed
        theirs.closedAt = try C.time("2026-12-16T09:59:58Z")
        for other in try [day([], close: missed), day([], close: theirs), day(commits, close: theirs)] {
            let merged = try symmetric(reopened, other, Merge.days)
            XCTAssertEqual(merged.close, met)
            XCTAssertEqual(merged.goalMetAt, t)
            XCTAssertEqual(merged.commits.count, 2)
            // Syncing the same versions again changes nothing.
            XCTAssertEqual(try symmetric(merged, other, Merge.days), merged)
            XCTAssertEqual(try symmetric(merged, reopened, Merge.days), merged)
        }
        XCTAssertEqual(try threeWay(reopened, try day([], close: missed), try day(commits, close: theirs),
                                    Merge.days).close, met)
    }

    func testAClosedDayKeepsItsGoalWhenAnotherDeviceStillHasItOpen() throws {
        let t = try C.time("2026-12-15T15:00:00Z")
        let met = DayClose(goal: 1, counted: 1, kind: .counting, closedAt: try C.time("2026-12-16T10:00:00Z"))
        let closed = try day([C.direct(1, at: t)], goalMetAt: t, close: met)
        let open = try day([C.direct(1, at: t), C.direct(2, at: t)], goalMetAt: t)
        let merged = try symmetric(closed, open, Merge.days)
        XCTAssertEqual(merged.close, met)
        XCTAssertEqual(merged.goalMetAt, t)
    }

    func testTwoClosesPreferMetThenHigherCountThenEarlier() throws {
        let early = try C.time("2026-12-16T10:00:00Z")
        let late = try C.time("2026-12-16T11:00:00Z")
        let missed = DayClose(goal: 2, counted: 1, kind: .counting, closedAt: early)
        let met = DayClose(goal: 2, counted: 2, kind: .counting, closedAt: late)
        XCTAssertEqual(symmetric(missed, met) { Merge.close($0, $1)! }, met)

        let fewer = DayClose(goal: 3, counted: 1, kind: .counting, closedAt: early)
        let more = DayClose(goal: 3, counted: 2, kind: .counting, closedAt: late)
        XCTAssertEqual(symmetric(fewer, more) { Merge.close($0, $1)! }, more)

        let first = DayClose(goal: 3, counted: 2, kind: .counting, closedAt: early)
        XCTAssertEqual(symmetric(first, more) { Merge.close($0, $1)! }, first)
    }

    func testTheCloseCountedByTheLaterDayEndWins() throws {
        let closedAt = try C.time("2026-12-16T10:00:00Z")
        let older = DayEndBasis(dayEnd: .fourAM, timeZone: "America/Chicago",
                                changedAt: try C.time("2026-12-01T00:00:00Z"))
        let newer = DayEndBasis(dayEnd: try C.dayEnd(120), timeZone: "America/Chicago",
                                changedAt: try C.time("2026-12-16T18:00:00Z"))
        // Worked out again for the 2:00 AM day end: a commit left, the day
        // is missed. A device still on 4:00 AM closed it later, met.
        let reworked = DayClose(goal: 2, counted: 1, kind: .counting, closedAt: closedAt, countedBy: newer)
        let stale = DayClose(goal: 2, counted: 2, kind: .counting,
                             closedAt: try C.time("2026-12-16T12:00:00Z"), countedBy: older)
        XCTAssertEqual(symmetric(reworked, stale) { Merge.close($0, $1)! }, reworked)

        // The day keeps the reworked close's "met" time, not the earlier one.
        let t = try C.time("2026-12-15T15:00:00Z")
        let late = try C.time("2026-12-16T08:30:00Z")
        let commits = [try C.direct(1, at: t), try C.direct(2, at: late)]
        let met = DayClose(goal: 2, counted: 2, kind: .counting, closedAt: closedAt, countedBy: newer)
        let staleMet = DayClose(goal: 1, counted: 1, kind: .counting, closedAt: closedAt, countedBy: older)
        let merged = try symmetric(try day(commits, goalMetAt: late, close: met),
                                   try day(commits, goalMetAt: t, close: staleMet), Merge.days)
        XCTAssertEqual(merged.close, met)
        XCTAssertEqual(merged.goalMetAt, late)

        // A close from before the field counts as counted by the earliest,
        // so three closes merge the same in any order.
        let unstamped = DayClose(goal: 2, counted: 2, kind: .counting, closedAt: closedAt)
        XCTAssertEqual(symmetric(reworked, unstamped) { Merge.close($0, $1)! }, reworked)
        let closes = [reworked, unstamped, stale]
        let merged3 = Set([[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]].map { order in
            order.dropFirst().reduce(closes[order[0]]) { Merge.close($0, closes[$1])! }.counted
        })
        XCTAssertEqual(merged3, [reworked.counted])
    }

    func testADayOffBeatsAMissedClose() throws {
        let closedAt = try C.time("2026-12-16T10:00:00Z")
        let dayOff = DayClose(goal: 2, counted: 0, kind: .dayOff, closedAt: closedAt)
        let missed = DayClose(goal: 2, counted: 1, kind: .counting, closedAt: closedAt)
        let met = DayClose(goal: 1, counted: 1, kind: .counting, closedAt: closedAt)
        XCTAssertEqual(symmetric(dayOff, missed) { Merge.close($0, $1)! }, dayOff)
        XCTAssertEqual(symmetric(dayOff, met) { Merge.close($0, $1)! }, met)
    }

    func testCommitsThatTieMergeTheSameOnEveryDevice() throws {
        let t = try C.time("2026-12-15T15:00:00Z")
        var a = try C.direct(1, at: t)
        a.messageLine = "Fix the shield"
        var b = try C.direct(1, at: t)
        b.messageLine = "Fix the shield button"
        b.branch = "fix"
        let merged = try symmetric(try day([a]), try day([b]), Merge.days)
        XCTAssertEqual(merged.commits.count, 1)
    }

    func testFieldsFromANewerVersionAreKeptWhicheverIsLocal() throws {
        let t = try C.time("2026-12-15T15:00:00Z")
        let older = try day([C.direct(1, at: t)])
        let newer = try withNewerField(try day([C.direct(2, at: t)]))
        XCTAssertFalse(newer.unknown.isEmpty)
        let merged = try symmetric(older, newer, Merge.days)
        XCTAssertEqual(merged.unknown, newer.unknown)
        XCTAssertEqual(merged.commits.count, 2)
    }

    func testDaysMergeTheSameWithThreeDevices() throws {
        let t = try C.time("2026-12-15T15:00:00Z")
        let a = try day([C.direct(1, at: t)], goalMetAt: try C.time("2026-12-15T16:00:00Z"))
        let b = try day([C.direct(2, at: t, weight: 3, isSquash: true)], recapSeenAt: t)
        let c = try day([C.direct(1, at: t, weight: 2), C.direct(3, at: t)],
                        goalMetAt: try C.time("2026-12-15T15:30:00Z"))
        let merged = try threeWay(a, b, c, Merge.days)
        XCTAssertEqual(merged.commits.map(\.weight), [2, 3, 1])
        XCTAssertEqual(merged.goalMetAt, try C.time("2026-12-15T15:30:00Z"))
        XCTAssertEqual(merged.recapSeenAt, t)
    }

    func testDifferentDaysDontMerge() throws {
        let a = DayRecord(day: try C.day("2026-12-15"))
        let b = DayRecord(day: try C.day("2026-12-16"))
        XCTAssertThrowsError(try Merge.days(a, b)) { error in
            XCTAssertEqual(error as? Merge.DifferentDays, Merge.DifferentDays(local: a.day, remote: b.day))
        }
    }

    // MARK: Settings

    func testEachSettingTakesItsMostRecentChange() throws {
        let earlier = try C.time("2026-12-10T00:00:00Z")
        let later = try C.time("2026-12-11T00:00:00Z")
        let a = UserSettings(goal: Stamped(3, changedAt: later),
                             branchRule: Stamped(.defaultBranchOnly, changedAt: earlier))
        let b = UserSettings(goal: Stamped(5, changedAt: earlier), branchRule: Stamped(.anyBranch, changedAt: later))
        let merged = symmetric(a, b, Merge.settings)
        XCTAssertEqual(merged.goal.value, 3)
        XCTAssertEqual(merged.branchRule.value, .anyBranch)
    }

    func testTwoDevicesChangingDifferentSettingsOfflineBothKeepTheirChange() throws {
        let start = UserSettings.initial
        var phone = start
        phone.goal = Stamped(4, changedAt: try C.time("2026-12-10T09:00:00Z"))
        var pad = start
        pad.dayEnd = Stamped(try XCTUnwrap(DayEnd(minutesAfterMidnight: 5 * 60)),
                             changedAt: try C.time("2026-12-10T10:00:00Z"))
        let merged = symmetric(phone, pad, Merge.settings)
        XCTAssertEqual(merged.goal.value, 4)
        XCTAssertEqual(merged.dayEnd.value.minutesAfterMidnight, 5 * 60)
    }

    func testTheSameSettingTakesTheLaterChange() throws {
        var phone = UserSettings.initial
        phone.goal = Stamped(4, changedAt: try C.time("2026-12-10T09:00:00Z"))
        var pad = UserSettings.initial
        pad.goal = Stamped(2, changedAt: try C.time("2026-12-10T09:00:01Z"))
        XCTAssertEqual(symmetric(phone, pad, Merge.settings).goal.value, 2)
    }

    func testChangesAtTheSameInstantSettleTheSameOnEveryDevice() throws {
        let t = try C.time("2026-12-10T09:00:00Z")
        let merged = symmetric(Stamped(4, changedAt: t), Stamped(2, changedAt: t), Merge.stamped)
        XCTAssertTrue([2, 4].contains(merged.value))
    }

    func testOrgAndRepoEntriesMergeOneByOne() throws {
        let earlier = try C.time("2026-12-10T00:00:00Z")
        let later = try C.time("2026-12-11T00:00:00Z")
        var a = UserSettings.initial
        a.repoSwitches = ["rmsy/shipped": Stamped(false, changedAt: later),
                          "rmsy/old": Stamped(true, changedAt: earlier)]
        a.ownerSwitches = ["acme": Stamped(false, changedAt: earlier)]
        var b = UserSettings.initial
        b.repoSwitches = ["rmsy/shipped": Stamped(nil, changedAt: earlier), "rmsy/old": Stamped(nil, changedAt: later)]
        b.repoBranchRules = ["rmsy/shipped": Stamped(.anyBranch, changedAt: earlier)]
        let merged = symmetric(a, b, Merge.settings)
        XCTAssertEqual(merged.repoSwitches["rmsy/shipped"]?.value, false)
        XCTAssertEqual(merged.repoSwitches["rmsy/old"]?.value, .some(nil), "following the owner again is a change too")
        XCTAssertEqual(merged.ownerSwitches["acme"]?.value, false)
        XCTAssertEqual(merged.repoBranchRules["rmsy/shipped"]?.value, .anyBranch)
    }

    func testSettingsMergeTheSameWithThreeDevices() throws {
        var a = UserSettings.initial
        a.goal = Stamped(3, changedAt: try C.time("2026-12-10T00:00:00Z"))
        a.coAuthored = Stamped(false, changedAt: try C.time("2026-12-12T00:00:00Z"))
        var b = UserSettings.initial
        b.goal = Stamped(5, changedAt: try C.time("2026-12-11T00:00:00Z"))
        b.uncountedEmailsDismissed = ["a@example.com": try C.time("2026-12-11T00:00:00Z")]
        var c = UserSettings.initial
        c.notifications = Stamped(.bigMoments, changedAt: try C.time("2026-12-09T00:00:00Z"))
        c.uncountedEmailsDismissed = ["a@example.com": try C.time("2026-12-10T00:00:00Z")]
        let merged = threeWay(a, b, c, Merge.settings)
        XCTAssertEqual(merged.goal.value, 5)
        XCTAssertEqual(merged.coAuthored.value, false)
        XCTAssertEqual(merged.notifications.value, .bigMoments)
        XCTAssertEqual(merged.uncountedEmailsDismissed, ["a@example.com": try C.time("2026-12-10T00:00:00Z")])
    }

    // MARK: Accounts

    func testAnAccountRemovedOnOneDeviceStaysRemoved() throws {
        let removedAt = try C.time("2026-12-10T00:00:00Z")
        let removed = try C.account(C.work, removedAt: removedAt)
        // The other device, not knowing, marked it as needing reconnecting later.
        var stale = try C.account(C.work, state: .needsReconnect)
        stale.changedAt = try C.time("2026-12-12T00:00:00Z")
        let merged = symmetric(removed, stale, Merge.account)
        XCTAssertEqual(merged.removedAt, removedAt)
    }

    func testLinkingAgainAfterTheRemovalBringsItBack() throws {
        let removed = try C.account(C.work, removedAt: try C.time("2026-12-10T00:00:00Z"))
        let relinkedAt = try C.time("2026-12-12T00:00:00Z")
        let relinked = LinkedAccount(id: C.work, login: "user9001", linkedAt: relinkedAt, changedAt: relinkedAt)
        let merged = symmetric(removed, relinked, Merge.account)
        XCTAssertNil(merged.removedAt)
        XCTAssertEqual(merged.linkedAt, relinkedAt)
    }

    func testRemovedOnTwoDevicesKeepsTheEarliestRemoval() throws {
        let first = try C.account(C.work, removedAt: try C.time("2026-12-10T00:00:00Z"))
        let second = try C.account(C.work, removedAt: try C.time("2026-12-11T00:00:00Z"))
        XCTAssertEqual(symmetric(first, second, Merge.account), first)
    }

    func testAccountListsMergeByIDWithThreeDevices() throws {
        let removed = try C.account(C.work, removedAt: try C.time("2026-12-10T00:00:00Z"))
        var renamed = try C.account(C.isaac)
        renamed.login = "rmsy"
        renamed.changedAt = try C.time("2026-12-11T00:00:00Z")
        let a = [try C.account(C.isaac), try C.account(C.work)]
        let b = [renamed]
        let c = [removed]
        let merged = threeWay(a, b, c, Merge.accounts)
        XCTAssertEqual(merged.map(\.id), [C.work, C.isaac].sorted())
        XCTAssertEqual(merged.first { $0.id == C.isaac }?.login, "rmsy")
        XCTAssertNotNil(merged.first { $0.id == C.work }?.removedAt)
    }

    // MARK: Pass

    func testPassUsesInTheSameWeekMergeIntoOne() throws {
        let week = try C.day("2026-12-14")
        let phone = PassUse(week: week, startedAt: try C.time("2026-12-15T12:00:00Z"),
                            endsAt: try C.time("2026-12-15T13:00:00Z"), usedOn: UUID())
        let pad = PassUse(week: week, startedAt: try C.time("2026-12-15T14:00:00Z"),
                          endsAt: try C.time("2026-12-15T15:00:00Z"), usedOn: UUID())
        let merged = symmetric([phone], [pad], Merge.passUses)
        XCTAssertEqual(merged, [phone])
    }

    func testPassUsesInDifferentWeeksAreKept() throws {
        let first = PassUse(week: try C.day("2026-12-07"), startedAt: try C.time("2026-12-08T12:00:00Z"),
                            endsAt: try C.time("2026-12-08T13:00:00Z"))
        let second = PassUse(week: try C.day("2026-12-14"), startedAt: try C.time("2026-12-15T12:00:00Z"),
                             endsAt: try C.time("2026-12-15T13:00:00Z"))
        let third = PassUse(week: try C.day("2026-12-14"), startedAt: try C.time("2026-12-16T12:00:00Z"),
                            endsAt: try C.time("2026-12-16T13:00:00Z"))
        XCTAssertEqual(threeWay([first], [second], [third], Merge.passUses), [first, second])
    }

    func testPassUsesTieByThePassRule() throws {
        // Two uses that started at the same moment: the pass's own rule
        // picks, the earlier end and then the device, so every device, the
        // lock and the pass screen keep the same one.
        let start = try C.time("2026-12-15T12:00:00Z")
        func use(minutes: Double, on device: UUID) throws -> PassUse {
            PassUse(week: try C.day("2026-12-14"), startedAt: start, endsAt: start.addingTimeInterval(minutes * 60),
                    usedOn: device)
        }
        let short = try use(minutes: 30, on: UUID())
        let long = try use(minutes: 60, on: UUID())
        XCTAssertEqual(symmetric([long], [short], Merge.passUses), [short])
        let devices = [UUID(), UUID()].sorted { $0.uuidString < $1.uuidString }
        let first = try use(minutes: 60, on: devices[0])
        let second = try use(minutes: 60, on: devices[1])
        XCTAssertEqual(symmetric([second], [first], Merge.passUses), [first])
        XCTAssertEqual(Merge.passUses([second], [first]), PassRules.merged([second, first]))
    }

    func testPassUsesDifferingOnlyInNewerFieldsPickTheSameWhicheverIsLocal() throws {
        let use = PassUse(week: try C.day("2026-12-14"), startedAt: try C.time("2026-12-15T12:00:00Z"),
                          endsAt: try C.time("2026-12-15T13:00:00Z"), usedOn: UUID())
        let newer = try withNewerField(use)
        XCTAssertNotEqual(newer, use)
        XCTAssertEqual(symmetric([use], [newer], Merge.passUses).count, 1)
        _ = threeWay([use], [newer], [], Merge.passUses)
    }

    // MARK: Markers and the repo list

    func testMarkersMerge() throws {
        let earlier = try C.time("2026-12-10T00:00:00Z")
        let later = try C.time("2026-12-11T00:00:00Z")
        let a = SyncedMarkers(startFresh: Stamped(try C.day("2026-12-01"), changedAt: earlier),
                              lastReviewPromptAt: earlier, dismissedMessages: ["welcome": later])
        let b = SyncedMarkers(streakEndedSeen: Stamped(try C.day("2026-12-09"), changedAt: later),
                              startFresh: Stamped(nil, changedAt: later),
                              lastReviewPromptAt: later, dismissedMessages: ["welcome": earlier, "tip": later])
        let merged = symmetric(a, b, Merge.markers)
        XCTAssertEqual(merged.startFresh.value, nil, "undoing Start fresh later wins")
        XCTAssertEqual(merged.streakEndedSeen.value, try C.day("2026-12-09"))
        XCTAssertEqual(merged.lastReviewPromptAt, later)
        XCTAssertEqual(merged.dismissedMessages, ["welcome": earlier, "tip": later])
    }

    func testTheRepoListTakesTheLatestRead() throws {
        let old = RepoCatalog(repos: [.init(fullName: "rmsy/old", isPrivate: false)],
                              updatedAt: try C.time("2026-12-10T00:00:00Z"))
        let new = RepoCatalog(repos: [.init(fullName: "rmsy/shipped", isPrivate: false)],
                              updatedAt: try C.time("2026-12-11T00:00:00Z"))
        XCTAssertEqual(symmetric(old, new, Merge.repoCatalog), new)
        XCTAssertEqual(symmetric(RepoCatalog(), old, Merge.repoCatalog), old)
    }

    // MARK: Start fresh

    func testStartFreshHidesEarlierDaysWithoutDeletingThem() throws {
        let days = try ["2026-12-01", "2026-12-10", "2026-12-11"].map { DayRecord(day: try C.day($0)) }
        var markers = SyncedMarkers()
        XCTAssertEqual(StartFresh.visible(days, markers: markers), days)
        markers.startFresh = StartFresh.marker(from: try C.day("2026-12-10"), at: try C.time("2026-12-10T12:00:00Z"))
        XCTAssertEqual(StartFresh.visible(days, markers: markers).map(\.day.rawValue), ["2026-12-10", "2026-12-11"])
        XCTAssertTrue(StartFresh.hides(try C.day("2026-12-01"), markers: markers))
        XCTAssertEqual(days.count, 3)
    }
}
