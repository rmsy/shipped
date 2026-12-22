// ProgressTests.swift
import XCTest
@testable import SharedKit

final class ProgressTests: XCTestCase {
    /// December 15, 2026 in Chicago runs from 10:00 UTC that day to 10:00
    /// UTC on December 16; December 17 from 10:00 UTC on the 17th.
    private func record(_ day: String, _ commits: [CommitRecord]) throws -> DayRecord {
        DayLedger.adding(commits, to: DayRecord(day: try Counting.day(day)))
    }

    private func counted(_ record: DayRecord, _ settings: UserSettings) throws -> Int {
        try DayProgress.counted(record, settings: settings, timeZone: try Counting.chicago())
    }

    private func met(_ record: DayRecord, _ settings: UserSettings) throws -> Bool {
        try DayProgress.isGoalMet(record, settings: settings, timeZone: try Counting.chicago())
    }

    private func close(_ record: DayRecord, _ settings: UserSettings, lapsed: Bool = false,
                       at closedAt: String = "2026-12-20T10:00:00Z") throws -> DayRecord {
        try DayProgress.closeDay(record, settings: settings, timeZone: try Counting.chicago(),
                                 closedAt: try Counting.time(closedAt), subscriptionLapsed: lapsed)
    }

    // MARK: The branch rule

    func testTheBranchRuleTable() throws {
        let pushed = try Counting.time("2026-12-15T18:00:00Z")
        let landed = try Counting.time("2026-12-17T18:00:00Z")
        // Pushed to a branch on the 15th, before it was merged.
        let onBranch = try Counting.commit(1, branch: "fix/23", receivedAt: pushed, landedAt: nil)
        // The same commit once merged on the 17th, kept in both days.
        let merged = try Counting.commit(1, branch: "fix/23", receivedAt: pushed, landedAt: landed)
        // A squash of 8, pushed straight to the default branch on the 15th.
        let squash = try Counting.direct(2, at: pushed, weight: 8, isSquash: true)

        struct Case {
            let name: String
            let rule: BranchRule
            let day: String
            let commits: [CommitRecord]
            let expected: Int
        }
        let cases = [
            Case(name: "branch push, before the merge", rule: .defaultBranchOnly, day: "2026-12-15",
                 commits: [onBranch], expected: 0),
            Case(name: "branch push, before the merge", rule: .anyBranch, day: "2026-12-15",
                 commits: [onBranch], expected: 1),
            Case(name: "merged later: push day", rule: .defaultBranchOnly, day: "2026-12-15",
                 commits: [merged], expected: 0),
            Case(name: "merged later: merge day", rule: .defaultBranchOnly, day: "2026-12-17",
                 commits: [merged], expected: 1),
            Case(name: "merged later: push day", rule: .anyBranch, day: "2026-12-15",
                 commits: [merged], expected: 1),
            Case(name: "merged later: merge day", rule: .anyBranch, day: "2026-12-17",
                 commits: [merged], expected: 0),
            Case(name: "squash of 8", rule: .defaultBranchOnly, day: "2026-12-15",
                 commits: [squash], expected: 8),
            Case(name: "squash of 8", rule: .anyBranch, day: "2026-12-15",
                 commits: [squash], expected: 1),
        ]
        for item in cases {
            let settings = try Counting.settings(branchRule: item.rule)
            XCTAssertEqual(try counted(try record(item.day, item.commits), settings), item.expected,
                           "\(item.name), \(item.rule), \(item.day)")
        }
    }

    func testARepoOverridesTheBranchRuleEachWay() throws {
        let pushed = try Counting.time("2026-12-15T18:00:00Z")
        let onBranch = try Counting.commit(1, branch: "fix/23", receivedAt: pushed, landedAt: nil)
        let day = try record("2026-12-15", [onBranch])

        var anyHere = try Counting.settings(branchRule: .defaultBranchOnly)
        anyHere.repoBranchRules = ["rmsy/shipped": Counting.stamped(.anyBranch)]
        XCTAssertEqual(try counted(day, anyHere), 1)

        var defaultHere = try Counting.settings(branchRule: .anyBranch)
        defaultHere.repoBranchRules = ["rmsy/shipped": Counting.stamped(.defaultBranchOnly)]
        XCTAssertEqual(try counted(day, defaultHere), 0)
    }

    func testACommitOutsideTheDayDoesNotCount() throws {
        let nextDayEnd = try Counting.time("2026-12-16T10:00:00Z")
        let day = try record("2026-12-15", [try Counting.direct(1, at: nextDayEnd),
                                            try Counting.direct(2, at: nextDayEnd.addingTimeInterval(-1))])
        XCTAssertEqual(try counted(day, try Counting.settings()), 1)
    }

    // MARK: Accounts and filters

    func testOneCommitUnderTwoAccountsCountsOnce() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let settings = try Counting.settings(accounts: [try Counting.account(Counting.isaac),
                                                        try Counting.account(Counting.work)])
        let day = try record("2026-12-15", [try Counting.direct(1, accounts: [Counting.isaac], at: time),
                                            try Counting.direct(1, accounts: [Counting.work], at: time)])
        XCTAssertEqual(try counted(day, settings), 1)

        // Even if a record somehow held it twice.
        var doubled = DayRecord(day: try Counting.day("2026-12-15"))
        doubled.commits = [try Counting.direct(1, accounts: [Counting.isaac], at: time),
                           try Counting.direct(1, accounts: [Counting.work], at: time)]
        XCTAssertEqual(try counted(doubled, settings), 1)
    }

    func testOnlyAccountsLinkedWhenTheCommitArrivedCount() throws {
        let before = try Counting.time("2026-12-15T16:00:00Z")
        let removed = try Counting.time("2026-12-15T17:00:00Z")
        let after = try Counting.time("2026-12-15T18:00:00Z")
        let settings = try Counting.settings(accounts: [try Counting.account(Counting.isaac, removedAt: removed)])
        let day = try record("2026-12-15", [try Counting.direct(1, at: before),
                                            try Counting.direct(2, at: after),
                                            try Counting.direct(3, accounts: [Counting.work], at: before)])
        XCTAssertEqual(try counted(day, settings), 1)
    }

    func testACoAuthoredCommitWithTheSettingOnAndOff() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let both = [try Counting.account(Counting.isaac), try Counting.account(Counting.work)]
        let day = try record("2026-12-15", [
            // Someone else's commit, with Isaac as co-author.
            try Counting.direct(1, accounts: [Counting.isaac], coAuthors: [Counting.isaac], at: time),
            // The work account wrote it, with Isaac as co-author.
            try Counting.direct(2, accounts: [Counting.isaac, Counting.work], coAuthors: [Counting.isaac], at: time),
            // From before co-authors were recorded: counts as authored.
            try Counting.direct(3, accounts: [Counting.isaac], at: time),
        ])
        var on = try Counting.settings(accounts: both)
        on.coAuthored = Counting.stamped(true)
        XCTAssertEqual(try counted(day, on), 3)
        var off = on
        off.coAuthored = Counting.stamped(false)
        XCTAssertEqual(try counted(day, off), 2)
        XCTAssertEqual(try DayProgress.countedCommits(day, settings: off, timeZone: try Counting.chicago())
                        .map(\.commit.id), [try Counting.id(2), try Counting.id(3)])
    }

    func testFiltersApply() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        var settings = try Counting.settings()
        settings.ownerSwitches = ["acme-co": Counting.stamped(false)]
        settings.repoSwitches = ["acme-co/site": Counting.stamped(true)]
        let day = try record("2026-12-15", [try Counting.direct(1, repo: "rmsy/shipped", at: time),
                                            try Counting.direct(2, repo: "acme-co/api", at: time),
                                            try Counting.direct(3, repo: "Acme-Co/Site", at: time)])
        XCTAssertEqual(try counted(day, settings), 2)
    }

    // MARK: The goal

    func testTheGoalInEffectNowDecides() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let day = try record("2026-12-15", [try Counting.direct(1, at: time), try Counting.direct(2, at: time)])
        // Met at 2; raising it to 3 unmeets it; lowering it to 1 meets it.
        XCTAssertTrue(try met(day, try Counting.settings(goal: 2)))
        XCTAssertFalse(try met(day, try Counting.settings(goal: 3)))
        XCTAssertTrue(try met(day, try Counting.settings(goal: 1)))
    }

    func testWhenTheGoalWasMet() throws {
        let day = try record("2026-12-15", [
            try Counting.direct(3, at: try Counting.time("2026-12-15T20:00:00Z")),
            try Counting.direct(1, at: try Counting.time("2026-12-15T18:00:00Z")),
            try Counting.direct(2, at: try Counting.time("2026-12-15T19:00:00Z")),
        ])
        let chicago = try Counting.chicago()
        XCTAssertEqual(try DayProgress.goalMetAt(day, settings: try Counting.settings(goal: 2), timeZone: chicago),
                       try Counting.time("2026-12-15T19:00:00Z"))
        XCTAssertNil(try DayProgress.goalMetAt(day, settings: try Counting.settings(goal: 4), timeZone: chicago))
    }

    // MARK: Which days count

    func testCountingDaysAndDaysOff() throws {
        let weekdays = try Counting.settings()
        XCTAssertTrue(DayProgress.isCountingDay(try Counting.day("2026-12-18"), settings: weekdays))
        XCTAssertFalse(DayProgress.isCountingDay(try Counting.day("2026-12-19"), settings: weekdays))

        var weekends = weekdays
        weekends.countingDays = Counting.stamped(try XCTUnwrap(CountingDays([.saturday, .sunday])))
        XCTAssertFalse(DayProgress.isCountingDay(try Counting.day("2026-12-18"), settings: weekends))
        XCTAssertTrue(DayProgress.isCountingDay(try Counting.day("2026-12-19"), settings: weekends))
    }

    func testADaysKind() throws {
        let settings = try Counting.settings()
        let friday = try Counting.day("2026-12-18")
        let saturday = try Counting.day("2026-12-19")
        XCTAssertEqual(DayProgress.kind(of: friday, settings: settings, subscriptionLapsed: false), .counting)
        XCTAssertEqual(DayProgress.kind(of: friday, settings: settings, subscriptionLapsed: true), .lapsed)
        XCTAssertEqual(DayProgress.kind(of: saturday, settings: settings, subscriptionLapsed: false), .dayOff)
        XCTAssertEqual(DayProgress.kind(of: saturday, settings: settings, subscriptionLapsed: true), .dayOff,
                       "a day off wins over a lapsed subscription")
    }

    // MARK: Closing a day

    func testClosingADayKeepsTheGoalWhetherItWasMetAndWhen() throws {
        let day = try record("2026-12-15", [
            try Counting.direct(1, at: try Counting.time("2026-12-15T18:00:00Z")),
            try Counting.direct(2, at: try Counting.time("2026-12-15T19:00:00Z")),
        ])
        let settings = try Counting.settings(goal: 2)
        let closed = try close(day, settings, at: "2026-12-16T10:00:00Z")
        XCTAssertEqual(closed.close, DayClose(goal: 2, counted: 2, kind: .counting,
                                              closedAt: try Counting.time("2026-12-16T10:00:00Z"),
                                              countedBy: DayEndBasis(settings, timeZone: try Counting.chicago())))
        XCTAssertEqual(closed.close?.met, true)
        XCTAssertEqual(closed.goalMetAt, try Counting.time("2026-12-15T19:00:00Z"))
        XCTAssertEqual(closed.commits, day.commits)

        let missed = try close(day, try Counting.settings(goal: 3))
        XCTAssertEqual(missed.close?.met, false)
        XCTAssertNil(missed.goalMetAt)
    }

    func testAClosedDayIsNotRewrittenByLaterChanges() throws {
        let chicago = try Counting.chicago()
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let day = try record("2026-12-15", [try Counting.direct(1, at: time), try Counting.direct(2, at: time)])
        let closed = try close(day, try Counting.settings(goal: 2))

        // Later: a higher goal, the repo turned off, the other branch rule.
        var changed = try Counting.settings(goal: 5, branchRule: .anyBranch)
        changed.ownerSwitches = ["rmsy": Counting.stamped(false)]
        XCTAssertEqual(try close(closed, changed, lapsed: true, at: "2026-12-21T10:00:00Z"), closed)
        XCTAssertEqual(try counted(closed, changed), 2)
        XCTAssertTrue(try met(closed, changed))
        XCTAssertEqual(try DayProgress.goalMetAt(closed, settings: changed, timeZone: chicago), time)

        // A late commit is kept without changing how the day ended.
        let late = DayLedger.adding([try Counting.direct(3, at: time)], to: closed)
        XCTAssertEqual(late.commits.count, 3)
        XCTAssertEqual(late.close, closed.close)
        XCTAssertEqual(late.goalMetAt, closed.goalMetAt)
        XCTAssertEqual(try counted(late, try Counting.settings(goal: 2)), 2)
    }

    func testClosingADayOffOrALapsedDay() throws {
        let settings = try Counting.settings()
        // Saturday, December 19, with a commit that would meet the goal.
        let saturday = try record("2026-12-19", [try Counting.direct(1, at: try Counting.time("2026-12-19T18:00:00Z"))])
        let off = try close(saturday, settings)
        XCTAssertEqual(off.close?.kind, .dayOff)
        XCTAssertEqual(off.close?.counted, 1)
        XCTAssertNil(off.goalMetAt, "a day off isn't met")
        XCTAssertEqual(try close(saturday, settings, lapsed: true).close?.kind, .dayOff)
        // Friday, December 18.
        let friday = DayRecord(day: try Counting.day("2026-12-18"))
        XCTAssertEqual(try close(friday, settings, lapsed: true).close?.kind, .lapsed)
        XCTAssertEqual(try close(friday, settings).close?.kind, .counting)
    }

    // MARK: Moving a closed day's bounds

    /// December 15 by a 4:00 AM day end, in Chicago: 10:00 UTC on the 15th
    /// to 10:00 UTC on the 16th.
    private func fifteenthByFourAM() throws -> DayInterval {
        try DayBoundary.interval(of: try Counting.day("2026-12-15"), dayEnd: .fourAM, timeZone: try Counting.chicago())
    }

    /// `day` (December 15) worked out again with its end moved to `end`.
    private func moveEnd(_ day: DayRecord, to end: Date, _ settings: UserSettings) throws -> DayRecord {
        let closed = try fifteenthByFourAM()
        return DayProgress.movingBounds(of: day, closed: closed,
                                        to: DayInterval(day: closed.day, start: closed.start, end: end),
                                        settings: settings)
    }

    /// December 15 closed by a 4:00 AM day end.
    private func closed(_ commits: [CommitRecord], goal: Int, lapsed: Bool = false) throws -> DayRecord {
        var settings = try Counting.settings(goal: goal)
        settings.dayEnd = Counting.stamped(.fourAM)
        return try close(try record("2026-12-15", commits), settings, lapsed: lapsed,
                         at: "2026-12-16T10:00:00Z")
    }

    func testAnEarlierEndTakesTheCommitsThatLeftOffAMetDay() throws {
        let settings = try Counting.settings(goal: 2)
        let morning = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        // 2:30 AM on the 16th, and 3:00 AM.
        let late = try Counting.direct(2, at: try Counting.time("2026-12-16T08:30:00Z"))
        let later = try Counting.direct(3, at: try Counting.time("2026-12-16T09:00:00Z"))
        let day = try closed([morning, late, later], goal: 2)
        XCTAssertEqual(day.close?.counted, 3)
        XCTAssertEqual(day.goalMetAt, late.landedAt)

        // A 2:00 AM day end: the day now ends at 08:00 UTC.
        let moved = try moveEnd(day, to: try Counting.time("2026-12-16T08:00:00Z"), settings)
        XCTAssertEqual(moved.close?.counted, 1)
        XCTAssertEqual(moved.close?.met, false)
        XCTAssertNil(moved.goalMetAt)
        XCTAssertEqual(moved.close?.goal, 2)
        XCTAssertEqual(moved.close?.closedAt, day.close?.closedAt)
        XCTAssertEqual(moved.commits, day.commits, "nothing is removed")
    }

    func testAnEarlierEndCanKeepADayMetAndFindsItsNewMetTime() throws {
        let settings = try Counting.settings(goal: 2)
        let first = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        let second = try Counting.direct(2, at: try Counting.time("2026-12-15T20:00:00Z"))
        let late = try Counting.direct(3, at: try Counting.time("2026-12-16T08:30:00Z"))
        var day = try closed([first, second, late], goal: 2)
        // Met at 2:30 AM as far as the close knew, as when the "met" time
        // came from another device.
        day.goalMetAt = late.landedAt
        let moved = try moveEnd(day, to: try Counting.time("2026-12-16T08:00:00Z"), settings)
        XCTAssertEqual(moved.close?.counted, 2)
        XCTAssertEqual(moved.close?.met, true)
        XCTAssertEqual(moved.goalMetAt, second.landedAt)

        // A "met" time before the new end stands.
        day.goalMetAt = second.landedAt
        XCTAssertEqual(try moveEnd(day, to: try Counting.time("2026-12-16T08:00:00Z"), settings).goalMetAt, second.landedAt)
    }

    func testALaterEndAddsTheCommitsThatCameInAndCanMeetTheGoal() throws {
        let settings = try Counting.settings(goal: 3)
        let morning = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        let day = try closed([morning], goal: 3)
        XCTAssertEqual(day.close?.met, false)
        // Re-filed by a 6:00 AM day end: 4:30 and 5:00 AM on the 16th came
        // in from the day after, and a squash of 3 at 5:30.
        let first = try Counting.direct(2, at: try Counting.time("2026-12-16T10:30:00Z"))
        let squash = try Counting.direct(3, at: try Counting.time("2026-12-16T11:30:00Z"), weight: 3, isSquash: true)
        let refiled = DayLedger.adding([first, squash], to: day)
        let moved = try moveEnd(refiled, to: try Counting.time("2026-12-16T12:00:00Z"), settings)
        XCTAssertEqual(moved.close?.counted, 5, "the squash moves with its whole weight")
        XCTAssertEqual(moved.close?.met, true)
        XCTAssertEqual(moved.goalMetAt, squash.landedAt)
    }

    func testCommitsThatStayCountAsTheDayClosedWhateverTheFiltersSayNow() throws {
        let other = try Counting.direct(1, repo: "rmsy/other", at: try Counting.time("2026-12-15T15:00:00Z"))
        let morning = try Counting.direct(2, at: try Counting.time("2026-12-15T16:00:00Z"))
        let late = try Counting.direct(3, at: try Counting.time("2026-12-16T08:30:00Z"))
        let day = try closed([other, morning, late], goal: 2)
        XCTAssertEqual(day.close?.counted, 3)
        // rmsy/other is turned off since.
        var settings = try Counting.settings(goal: 2)
        settings.repoSwitches["rmsy/other"] = Counting.stamped(false)
        let moved = try moveEnd(day, to: try Counting.time("2026-12-16T08:00:00Z"), settings)
        XCTAssertEqual(moved.close?.counted, 2)
        XCTAssertEqual(moved.close?.met, true)
    }

    func testAnEndNoCommitCrossedOrAnOpenDayIsUnchanged() throws {
        let settings = try Counting.settings(goal: 2)
        let morning = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        let day = try closed([morning], goal: 2)
        let earlier = try Counting.time("2026-12-16T08:00:00Z")
        XCTAssertEqual(try moveEnd(day, to: earlier, settings), day)
        let open = try record("2026-12-15", [try Counting.direct(2, at: try Counting.time("2026-12-16T08:30:00Z"))])
        XCTAssertEqual(try moveEnd(open, to: earlier, settings), open)
    }

    func testALapsedDayKeepsItsKindAndStaysUnmet() throws {
        let settings = try Counting.settings(goal: 1)
        let late = try Counting.direct(1, at: try Counting.time("2026-12-16T10:30:00Z"))
        var day = try closed([], goal: 1, lapsed: true)
        XCTAssertEqual(day.close?.kind, .lapsed)
        day = DayLedger.adding([late], to: day)
        let moved = try moveEnd(day, to: try Counting.time("2026-12-16T12:00:00Z"), settings)
        XCTAssertEqual(moved.close?.counted, 1)
        XCTAssertEqual(moved.close?.kind, .lapsed)
        XCTAssertEqual(moved.close?.met, false)
        XCTAssertNil(moved.goalMetAt)
    }

    // MARK: Commits received in time that arrived late (#565)

    /// `day` after the Worker delivered `commits`, which it didn't hold.
    private func late(_ day: DayRecord, _ commits: [CommitRecord], _ settings: UserSettings) throws -> DayRecord {
        try DayProgress.countingLate(DayLedger.adding(commits, to: day), delivered: commits, since: day,
                                     dayBefore: nil, settings: settings, timeZone: try Counting.chicago())
    }

    /// `day`, which holds `commits` already, after the Worker delivered them.
    private func redelivered(_ day: DayRecord, _ commits: [CommitRecord],
                             _ settings: UserSettings) throws -> DayRecord {
        try DayProgress.countingLate(day, delivered: commits, since: day, dayBefore: nil, settings: settings,
                                     timeZone: try Counting.chicago())
    }

    func testLateCommitsReceivedInsideAClosedDayMeetIt() throws {
        let settings = try Counting.settings(goal: 2)
        let day = try closed([], goal: 2)
        XCTAssertEqual(day.close?.met, false)
        // 11:50 PM and 11:51 PM on the 15th.
        let first = try Counting.direct(1, at: try Counting.time("2026-12-16T05:50:00Z"))
        let second = try Counting.direct(2, at: try Counting.time("2026-12-16T05:51:00Z"))

        let met = try late(day, [first, second], settings)
        var close = try XCTUnwrap(day.close)
        close.counted = 2
        XCTAssertEqual(met.close, close, "the goal, kind, close time and day end stay")
        XCTAssertEqual(met.close?.met, true)
        XCTAssertEqual(met.goalMetAt, second.landedAt)
        XCTAssertEqual(met.commits.count, 2)
    }

    func testALateCommitCountsByTheDayEndTheCloseNames() throws {
        // The day closed by a 4:00 AM day end; the setting is now 2:00 AM.
        var settings = try Counting.settings(goal: 1)
        settings.dayEnd = Stamped(try Counting.dayEnd(120), changedAt: try Counting.time("2026-12-18T00:00:00Z"))
        let day = try closed([], goal: 1)
        let threeAM = try Counting.direct(1, at: try Counting.time("2026-12-16T09:00:00Z"))
        let pastFour = try Counting.direct(2, at: try Counting.time("2026-12-16T10:01:00Z"))

        XCTAssertEqual(try late(day, [threeAM], settings).close?.met, true)
        XCTAssertEqual(try late(day, [pastFour], settings), DayLedger.adding([pastFour], to: day),
                       "received a minute after the day ended")

        // A close from before the day end was recorded counts by the setting.
        var unnamed = day
        unnamed.close?.countedBy = nil
        XCTAssertEqual(try late(unnamed, [threeAM], settings).close?.met, false)
    }

    func testACommitTheDayAlreadyHeldCountsOnlyWhereTheCloseIsShort() throws {
        let settings = try Counting.settings(goal: 2)
        let onTime = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        let day = try closed([onTime], goal: 2)
        XCTAssertEqual(day.close?.counted, 1)

        // Delivered again, the commit the close counted adds nothing.
        XCTAssertEqual(try redelivered(day, [onTime], settings), day)

        // iCloud added another after the day closed. Delivered by itself,
        // nothing says the close didn't count it; with the one the close
        // counted, one of the two can't have counted.
        let synced = try Counting.direct(2, at: try Counting.time("2026-12-16T05:50:00Z"))
        let held = DayLedger.adding([synced], to: day)
        XCTAssertEqual(try redelivered(held, [synced], settings), held)
        let met = try redelivered(held, [onTime, synced], settings)
        XCTAssertEqual(met.close?.counted, 2)
        XCTAssertEqual(met.goalMetAt, synced.landedAt)
        XCTAssertEqual(try redelivered(met, [onTime, synced], settings), met)
    }

    func testACommitTheWorkerDidNotDeliverNeverRaisesACount() throws {
        let settings = try Counting.settings(goal: 2)
        let onTime = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        let day = try closed([onTime], goal: 2)
        // The gap fill added a commit after the day closed, with a time
        // inside it. Then the log delivers the counted one again.
        let fromGitHub = try Counting.direct(2, at: try Counting.time("2026-12-16T05:50:00Z"))
        let held = DayLedger.adding([fromGitHub], to: day)
        XCTAssertEqual(try redelivered(held, [onTime], settings), held)
    }

    func testARuleChangedSinceTheCloseIsNotMistakenForALateCommit() throws {
        // Closed at 1 of 2: one commit counted, and one from a repo that was
        // switched off.
        var then = try Counting.settings(goal: 2)
        then.dayEnd = Counting.stamped(.fourAM)
        then.repoSwitches["rmsy/other"] = Counting.stamped(false)
        let counted = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        let other = try Counting.direct(2, repo: "rmsy/other", at: try Counting.time("2026-12-15T16:00:00Z"))
        let day = try close(try record("2026-12-15", [counted, other]), then, at: "2026-12-16T10:00:00Z")
        XCTAssertEqual(day.close?.counted, 1)

        // The repo is switched on the next morning; then the log delivers
        // both commits again.
        var now = then
        now.repoSwitches["rmsy/other"] = Stamped(true, changedAt: try Counting.time("2026-12-16T14:00:00Z"))
        XCTAssertEqual(try redelivered(day, [counted, other], now), day)
    }

    func testALateCommitWhoseRuleChangedSinceTheCloseDoesNotCount() throws {
        // Closed at 0 of 1 with the repo switched off.
        var then = try Counting.settings(goal: 1)
        then.dayEnd = Counting.stamped(.fourAM)
        then.repoSwitches["rmsy/other"] = Counting.stamped(false)
        let day = try close(try record("2026-12-15", []), then, at: "2026-12-16T10:00:00Z")
        // Switched on the next morning, before the log delivers the commit
        // pushed there in time.
        var now = then
        now.repoSwitches["rmsy/other"] = Stamped(true, changedAt: try Counting.time("2026-12-16T14:00:00Z"))
        let other = try Counting.direct(1, repo: "rmsy/other", at: try Counting.time("2026-12-16T05:50:00Z"))
        XCTAssertEqual(try late(day, [other], now), DayLedger.adding([other], to: day))

        // The same for its owner's switch, its branch rule and the
        // co-authored setting.
        let after = try Counting.time("2026-12-16T14:00:00Z")
        var owner = then
        owner.ownerSwitches["rmsy"] = Stamped(true, changedAt: after)
        var rule = then
        rule.repoBranchRules["rmsy/shipped"] = Stamped(.anyBranch, changedAt: after)
        var coAuthored = then
        coAuthored.coAuthored = Stamped(true, changedAt: after)
        let lateOne = try Counting.direct(2, at: try Counting.time("2026-12-16T05:50:00Z"))
        for changed in [owner, rule, coAuthored] {
            XCTAssertEqual(try late(day, [lateOne], changed).close?.counted, 0)
        }
        // A change to another repo leaves it counting.
        XCTAssertEqual(try late(day, [lateOne], now).close?.met, true)
    }

    func testALateCommitNeverCountsOnTwoClosedDays() throws {
        // The day end moved from 4:00 AM to 2:00 AM. The 15th was worked
        // out again by it and kept the start it closed with; the 14th
        // still ends at 4:00 AM on the 15th.
        var settings = try Counting.settings(goal: 1)
        settings.dayEnd = Counting.stamped(.fourAM)
        let fourAM = try close(try record("2026-12-14", []), settings, at: "2026-12-15T10:00:00Z")
        settings.dayEnd = Stamped(try Counting.dayEnd(120), changedAt: try Counting.time("2026-12-16T09:00:00Z"))
        let day = try close(try record("2026-12-15", []), settings, at: "2026-12-16T10:00:00Z")
        // 3:00 AM on the 15th: the 14th's.
        let threeAM = try Counting.direct(1, at: try Counting.time("2026-12-15T09:00:00Z"))
        let filed = DayLedger.adding([threeAM], to: day)

        XCTAssertEqual(try DayProgress.countingLate(filed, delivered: [threeAM], since: day,
                                                    dayBefore: fourAM.close, settings: settings,
                                                    timeZone: try Counting.chicago()), filed)
        // With no close the day before, the day starts by its own day end.
        XCTAssertEqual(try late(day, [threeAM], settings).close?.met, true)
    }

    func testATimeThatDidNotComeFromTheWorkerNeverPutsACommitInsideTheDay() throws {
        let settings = try Counting.settings(goal: 1)
        // The day holds the commit with a landing time read from GitHub,
        // inside the day; it didn't count when the day closed (its repo was
        // switched off then, say).
        let inside = try Counting.time("2026-12-16T05:50:00Z")
        var day = try closed([], goal: 1)
        day = DayLedger.adding([try Counting.direct(1, at: inside)], to: day)
        // The Worker has it pushed to a branch then, and landed after the
        // day ended.
        let fromWorker = try Counting.commit(1, branch: "feature", receivedAt: inside,
                                             landedAt: try Counting.time("2026-12-16T20:00:00Z"))
        let filed = DayLedger.adding([fromWorker], to: day)
        XCTAssertEqual(try DayProgress.countingLate(filed, delivered: [fromWorker], since: day, dayBefore: nil,
                                                    settings: settings, timeZone: try Counting.chicago()), filed)
    }

    func testALateCommitBringsAlongNothingTheFiltersHaveLetInSince() throws {
        // Closed with a commit from a repo that was switched off, since
        // switched on.
        var then = try Counting.settings(goal: 2)
        then.dayEnd = Counting.stamped(.fourAM)
        then.repoSwitches["rmsy/other"] = Counting.stamped(false)
        let other = try Counting.direct(1, repo: "rmsy/other", at: try Counting.time("2026-12-15T15:00:00Z"))
        let day = try close(try record("2026-12-15", [other]), then, at: "2026-12-16T10:00:00Z")
        XCTAssertEqual(day.close?.counted, 0)
        let now = try Counting.settings(goal: 2)

        let lateOne = try Counting.direct(2, at: try Counting.time("2026-12-16T05:50:00Z"))
        let result = try late(day, [lateOne], now)
        XCTAssertEqual(result.close?.counted, 1, "only the late commit")
        XCTAssertEqual(result.close?.met, false)
        XCTAssertNil(result.goalMetAt)
    }

    func testALateCommitCountsOnTopOfACloseTheFiltersNowCountLessFor() throws {
        // Closed at 2 of 3 with commits from a repo since switched off.
        var then = try Counting.settings(goal: 3)
        then.dayEnd = Counting.stamped(.fourAM)
        let counted = try [1, 2].map {
            try Counting.direct($0, repo: "rmsy/other", at: try Counting.time("2026-12-15T15:00:00Z"))
        }
        let day = try close(try record("2026-12-15", counted), then, at: "2026-12-16T10:00:00Z")
        var now = then
        now.repoSwitches["rmsy/other"] = Counting.stamped(false)

        let lateOne = try Counting.direct(3, at: try Counting.time("2026-12-16T05:50:00Z"))
        let result = try late(day, [lateOne], now)
        XCTAssertEqual(result.close?.counted, 3)
        XCTAssertEqual(result.close?.met, true)
        XCTAssertEqual(result.goalMetAt, lateOne.landedAt)
    }

    func testALateCommitLeavesAnOpenDayAndADayOffAsTheyAre() throws {
        let settings = try Counting.settings(goal: 1)
        let lateOne = try Counting.direct(1, at: try Counting.time("2026-12-16T05:50:00Z"))
        let open = try record("2026-12-15", [])
        XCTAssertEqual(try late(open, [lateOne], settings), DayLedger.adding([lateOne], to: open))

        let lapsed = try late(try closed([], goal: 1, lapsed: true), [lateOne], settings)
        XCTAssertEqual(lapsed.close?.counted, 1)
        XCTAssertEqual(lapsed.close?.kind, .lapsed)
        XCTAssertEqual(lapsed.close?.met, false)
        XCTAssertNil(lapsed.goalMetAt)
    }
}
