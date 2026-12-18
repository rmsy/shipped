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
        let closed = try close(day, try Counting.settings(goal: 2), at: "2026-12-16T10:00:00Z")
        XCTAssertEqual(closed.close, DayClose(goal: 2, counted: 2, kind: .counting,
                                              closedAt: try Counting.time("2026-12-16T10:00:00Z")))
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

    // MARK: Moving a closed day's end

    /// December 15 by a 4:00 AM day end, in Chicago: 10:00 UTC on the 15th
    /// to 10:00 UTC on the 16th.
    private func fifteenthByFourAM() throws -> DayInterval {
        try DayBoundary.interval(of: try Counting.day("2026-12-15"), dayEnd: .fourAM, timeZone: try Counting.chicago())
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
        let moved = DayProgress.movingEnd(of: day, closed: try fifteenthByFourAM(),
                                          to: try Counting.time("2026-12-16T08:00:00Z"), settings: settings)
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
        let moved = DayProgress.movingEnd(of: day, closed: try fifteenthByFourAM(),
                                          to: try Counting.time("2026-12-16T08:00:00Z"), settings: settings)
        XCTAssertEqual(moved.close?.counted, 2)
        XCTAssertEqual(moved.close?.met, true)
        XCTAssertEqual(moved.goalMetAt, second.landedAt)

        // A "met" time before the new end stands.
        day.goalMetAt = second.landedAt
        XCTAssertEqual(DayProgress.movingEnd(of: day, closed: try fifteenthByFourAM(),
                                             to: try Counting.time("2026-12-16T08:00:00Z"),
                                             settings: settings).goalMetAt, second.landedAt)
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
        let moved = DayProgress.movingEnd(of: refiled, closed: try fifteenthByFourAM(),
                                          to: try Counting.time("2026-12-16T12:00:00Z"), settings: settings)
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
        let moved = DayProgress.movingEnd(of: day, closed: try fifteenthByFourAM(),
                                          to: try Counting.time("2026-12-16T08:00:00Z"), settings: settings)
        XCTAssertEqual(moved.close?.counted, 2)
        XCTAssertEqual(moved.close?.met, true)
    }

    func testAnEndNoCommitCrossedOrAnOpenDayIsUnchanged() throws {
        let settings = try Counting.settings(goal: 2)
        let morning = try Counting.direct(1, at: try Counting.time("2026-12-15T15:00:00Z"))
        let day = try closed([morning], goal: 2)
        let earlier = try Counting.time("2026-12-16T08:00:00Z")
        XCTAssertEqual(DayProgress.movingEnd(of: day, closed: try fifteenthByFourAM(), to: earlier,
                                             settings: settings), day)
        let open = try record("2026-12-15", [try Counting.direct(2, at: try Counting.time("2026-12-16T08:30:00Z"))])
        XCTAssertEqual(DayProgress.movingEnd(of: open, closed: try fifteenthByFourAM(), to: earlier,
                                             settings: settings), open)
    }

    func testALapsedDayKeepsItsKindAndStaysUnmet() throws {
        let settings = try Counting.settings(goal: 1)
        let late = try Counting.direct(1, at: try Counting.time("2026-12-16T10:30:00Z"))
        var day = try closed([], goal: 1, lapsed: true)
        XCTAssertEqual(day.close?.kind, .lapsed)
        day = DayLedger.adding([late], to: day)
        let moved = DayProgress.movingEnd(of: day, closed: try fifteenthByFourAM(),
                                          to: try Counting.time("2026-12-16T12:00:00Z"), settings: settings)
        XCTAssertEqual(moved.close?.counted, 1)
        XCTAssertEqual(moved.close?.kind, .lapsed)
        XCTAssertEqual(moved.close?.met, false)
        XCTAssertNil(moved.goalMetAt)
    }
}
