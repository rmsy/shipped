// WidgetModelTests.swift
import XCTest
@testable import SharedKit

final class WidgetModelTests: XCTestCase {
    /// Thursday, December 17 2026, 2 PM in Chicago.
    private func thursday() throws -> Date { try Counting.time("2026-12-17T20:00:00Z") }
    /// When Thursday ends: Friday at 4 AM in Chicago.
    private func thursdayEnds() throws -> Date { try Counting.time("2026-12-18T10:00:00Z") }

    /// Today's record with `count` commits, each pushed at 1 PM.
    private func today(_ count: Int) throws -> DayRecord {
        let time = try Counting.time("2026-12-17T19:00:00Z")
        return DayRecord(day: try Counting.day("2026-12-17"),
                         commits: try (0..<count).map { try Counting.direct($0 + 1, at: time) })
    }

    /// A day that ended with its goal met.
    private func met(_ raw: String) throws -> DayRecord {
        DayRecord(day: try Counting.day(raw),
                  close: DayClose(goal: 5, counted: 5, kind: .counting, closedAt: try Counting.time("2026-12-01T10:00:00Z")))
    }

    private func model(_ days: [DayRecord], goal: Int = 5, lock: LockReason? = .goalNotMet,
                       accounts: [LinkedAccount]? = nil, at time: Date? = nil) throws -> WidgetModel {
        let input = WidgetInput(settings: try Counting.settings(goal: goal, accounts: accounts), days: days,
                                lastLock: lock.map { LockOutcome(reason: $0) })
        return try WidgetModel.make(input, at: time ?? thursday(), timeZone: Counting.chicago())
    }

    // MARK: States

    func testNothingYet() throws {
        let model = try model([])
        XCTAssertEqual(model.state, .counting(counted: 0, goal: 5))
        XCTAssertEqual(model.remaining, 5)
        XCTAssertEqual(model.fractionOfGoal, 0)
        XCTAssertFalse(model.isGoalMet)
        XCTAssertEqual(model.streak, 0)
        XCTAssertEqual(model.day, try Counting.day("2026-12-17"))
        XCTAssertEqual(model.dayEnds, try thursdayEnds())
    }

    func testThreeOfFive() throws {
        let model = try model([try today(3)])
        XCTAssertEqual(model.state, .counting(counted: 3, goal: 5))
        XCTAssertEqual(model.remaining, 2)
        XCTAssertEqual(try XCTUnwrap(model.fractionOfGoal), 0.6, accuracy: 0.0001)
        XCTAssertFalse(model.isGoalMet)
    }

    func testMet() throws {
        let model = try model([try met("2026-12-16"), try today(5)], lock: .goalMet)
        XCTAssertEqual(model.state, .counting(counted: 5, goal: 5))
        XCTAssertTrue(model.isGoalMet)
        XCTAssertEqual(model.remaining, 0)
        XCTAssertEqual(model.fractionOfGoal, 1)
        XCTAssertEqual(model.streak, 2, "today joins yesterday's streak once met")
    }

    func testSevenOfFiveStaysFull() throws {
        let model = try model([try today(7)], lock: .goalMet)
        XCTAssertEqual(model.state, .counting(counted: 7, goal: 5))
        XCTAssertTrue(model.isGoalMet)
        XCTAssertEqual(model.remaining, 0)
        XCTAssertEqual(model.fractionOfGoal, 1)
        XCTAssertEqual(model.streak, 1)
    }

    func testDayOff() throws {
        // Saturday, 2 PM in Chicago; weekdays count.
        let saturday = try Counting.time("2026-12-19T20:00:00Z")
        let commit = try Counting.direct(1, at: try Counting.time("2026-12-19T19:00:00Z"))
        let record = DayRecord(day: try Counting.day("2026-12-19"), commits: [commit])
        let model = try model([try met("2026-12-17"), try met("2026-12-18"), record], lock: .dayOff, at: saturday)
        XCTAssertEqual(model.state, .dayOff(counted: 1))
        XCTAssertNil(model.remaining)
        XCTAssertNil(model.fractionOfGoal)
        XCTAssertFalse(model.isGoalMet)
        XCTAssertEqual(model.streak, 2, "a day off neither adds to nor ends the streak")
    }

    func testNotSetUp() throws {
        for reason in [LockReason.notSetUp, .screenTimeOff, .appsUnreadable] {
            let model = try model([try met("2026-12-16"), try today(3)], lock: reason)
            XCTAssertEqual(model.state, .notSetUp, "\(reason)")
            XCTAssertEqual(model.streak, 0)
            XCTAssertNil(model.remaining)
            XCTAssertEqual(model.dayEnds, try thursdayEnds())
        }
    }

    func testSubscriptionEnded() throws {
        let model = try model([try met("2026-12-16"), try today(5)], lock: .subscriptionEnded)
        XCTAssertEqual(model.state, .subscriptionEnded)
        XCTAssertFalse(model.isGoalMet)
        XCTAssertEqual(model.streak, 0)
    }

    // MARK: Where the state comes from

    func testBeforeAnyLockDecisionNoLinkedAccountIsNotSetUp() throws {
        XCTAssertEqual(try model([], lock: nil, accounts: []).state, .notSetUp)
        let removed = try Counting.account(Counting.isaac, removedAt: try Counting.time("2026-12-10T00:00:00Z"))
        XCTAssertEqual(try model([], lock: nil, accounts: [removed]).state, .notSetUp)
        let nowhere = try Counting.account(Counting.isaac, state: .appNotInstalled)
        XCTAssertEqual(try model([], lock: nil, accounts: [nowhere]).state, .notSetUp)
        XCTAssertEqual(try model([try today(3)], lock: nil).state, .counting(counted: 3, goal: 5))
    }

    func testEveryOtherReasonShowsProgress() throws {
        // A decision from earlier never hides today's progress: a day off
        // decided on Sunday doesn't make Thursday one.
        for reason in [LockReason.dayOff, .passRunning, .goalMet, .goalNotMet, .reconnect] {
            XCTAssertEqual(try model([try today(3)], lock: reason).state, .counting(counted: 3, goal: 5), "\(reason)")
        }
    }

    func testTheGoalInEffectNow() throws {
        XCTAssertEqual(try model([try today(3)], goal: 2).state, .counting(counted: 3, goal: 2))
        XCTAssertTrue(try model([try today(3)], goal: 2).isGoalMet)
    }

    func testADayAlreadyClosedKeepsItsGoal() throws {
        var record = try today(3)
        record.close = DayClose(goal: 5, counted: 3, kind: .counting, closedAt: try thursday())
        let model = try model([record], goal: 2)
        XCTAssertEqual(model.state, .counting(counted: 3, goal: 5))
        XCTAssertFalse(model.isGoalMet)
        XCTAssertEqual(model.remaining, 2)
    }

    func testStreakBeforeTodayIsMetWaitsForToday() throws {
        // Today doesn't end the streak while it is open.
        let model = try model([try met("2026-12-15"), try met("2026-12-16"), try today(1)])
        XCTAssertEqual(model.streak, 2)
    }

    // MARK: Timeline

    func testTimelineClosesTodayForTomorrow() throws {
        let input = WidgetInput(settings: try Counting.settings(goal: 5),
                                days: [try met("2026-12-16"), try today(5)], lastLock: LockOutcome(reason: .goalMet))
        let entries = try WidgetModel.timeline(input, from: thursday(), timeZone: Counting.chicago())
        XCTAssertEqual(entries.map(\.date), [try thursday(), try thursdayEnds()])
        XCTAssertEqual(entries[0].model.streak, 2)
        let friday = entries[1].model
        XCTAssertEqual(friday.day, try Counting.day("2026-12-18"))
        XCTAssertEqual(friday.state, .counting(counted: 0, goal: 5))
        XCTAssertEqual(friday.streak, 2, "Thursday, met, carries the streak into Friday")
        XCTAssertEqual(friday.dayEnds, try Counting.time("2026-12-19T10:00:00Z"))
    }

    func testTimelineEndsTheStreakWhenTodayIsMissed() throws {
        let input = WidgetInput(settings: try Counting.settings(goal: 5),
                                days: [try met("2026-12-16"), try today(3)], lastLock: LockOutcome(reason: .goalNotMet))
        let entries = try WidgetModel.timeline(input, from: thursday(), timeZone: Counting.chicago())
        XCTAssertEqual(entries[0].model.streak, 1)
        XCTAssertEqual(entries[1].model.streak, 0)
    }

    func testTimelineWithNoRecordToday() throws {
        let input = WidgetInput(settings: try Counting.settings(goal: 5), days: [try met("2026-12-16")],
                                lastLock: LockOutcome(reason: .goalNotMet))
        let entries = try WidgetModel.timeline(input, from: thursday(), timeZone: Counting.chicago())
        XCTAssertEqual(entries[0].model.streak, 1)
        XCTAssertEqual(entries[1].model.streak, 0, "Thursday counted and nothing was shipped")
    }

    func testTimelineIntoADayOff() throws {
        // Friday 2 PM; Saturday is a day off.
        let friday = try Counting.time("2026-12-18T20:00:00Z")
        let record = DayRecord(day: try Counting.day("2026-12-18"),
                               commits: [try Counting.direct(1, at: try Counting.time("2026-12-18T19:00:00Z"))])
        let input = WidgetInput(settings: try Counting.settings(goal: 1), days: [record],
                                lastLock: LockOutcome(reason: .goalMet))
        let entries = try WidgetModel.timeline(input, from: friday, timeZone: Counting.chicago())
        XCTAssertEqual(entries[0].model.state, .counting(counted: 1, goal: 1))
        XCTAssertEqual(entries[1].model.state, .dayOff(counted: 0))
        XCTAssertEqual(entries[1].model.streak, 1)
    }

    // MARK: An emergency pass

    /// Thursday's input, 3 of 5 with `lock` the last decision.
    private func threeOfFive(_ lock: LockOutcome?) throws -> WidgetInput {
        WidgetInput(settings: try Counting.settings(goal: 5), days: [try today(3)], lastLock: lock)
    }

    private func appsAlreadyOpen(_ lock: LockOutcome?) throws -> Bool {
        try WidgetModel.make(threeOfFive(lock), at: thursday(), timeZone: Counting.chicago()).appsAlreadyOpen
    }

    func testARunningPassLeavesTheAppsOpen() throws {
        let pass = LockOutcome(reason: .passRunning, until: try thursday().addingTimeInterval(60))
        XCTAssertTrue(try appsAlreadyOpen(pass))
        let met = WidgetInput(settings: try Counting.settings(goal: 3), days: [try today(3)], lastLock: pass)
        XCTAssertFalse(try WidgetModel.make(met, at: thursday(), timeZone: Counting.chicago()).appsAlreadyOpen,
                       "nothing waits for a goal that is met")
    }

    func testAnEndedPassSaysNothingAboutNow() throws {
        XCTAssertFalse(try appsAlreadyOpen(LockOutcome(reason: .passRunning, until: try thursday())))
    }

    func testWithNoPassTheGoalOpensTheApps() throws {
        XCTAssertFalse(try appsAlreadyOpen(nil), "no decision yet")
        for reason in [LockReason.goalNotMet, .reconnect, .goalMet] {
            XCTAssertFalse(try appsAlreadyOpen(LockOutcome(reason: reason, until: try thursdayEnds())), "\(reason)")
        }
    }

    func testTimelineTurnsBackWhenThePassEnds() throws {
        let ends = try thursday().addingTimeInterval(30 * 60)
        let entries = try WidgetModel.timeline(threeOfFive(LockOutcome(reason: .passRunning, until: ends)),
                                               from: thursday(), timeZone: Counting.chicago())
        XCTAssertEqual(entries.map(\.date), [try thursday(), ends, try thursdayEnds()])
        XCTAssertEqual(entries.map(\.model.appsAlreadyOpen), [true, false, false])
        XCTAssertEqual(entries[1].model.state, .counting(counted: 3, goal: 5))
    }

    func testTimelineWithAPassPastTheDaysEnd() throws {
        // 3:30 AM on Friday, half an hour before Thursday ends.
        let now = try thursdayEnds().addingTimeInterval(-30 * 60)
        let ends = try thursdayEnds().addingTimeInterval(20 * 60)
        let entries = try WidgetModel.timeline(threeOfFive(LockOutcome(reason: .passRunning, until: ends)),
                                               from: now, timeZone: Counting.chicago())
        XCTAssertEqual(entries.map(\.date), [now, try thursdayEnds(), ends])
        XCTAssertEqual(entries.map(\.model.appsAlreadyOpen), [true, true, false])
        let friday = try Counting.day("2026-12-18")
        XCTAssertEqual(entries.map(\.model.day), [try Counting.day("2026-12-17"), friday, friday])
        XCTAssertEqual(entries[2].model.state, .counting(counted: 0, goal: 5))
    }

    // MARK: The latest commits

    /// A commit with a message, pushed straight to the default branch at
    /// `time`.
    private func commit(_ number: Int, _ line: String?, at time: String,
                        repo: String = "rmsy/shipped") throws -> CommitRecord {
        let time = try Counting.time(time)
        return CommitRecord(id: try Counting.id(number), repo: repo, branch: "main", defaultBranch: "main",
                            accounts: [Counting.isaac], receivedAt: time, landedAt: time, messageLine: line)
    }

    func testTheLatestCommitsNewestFirst() throws {
        let record = DayRecord(day: try Counting.day("2026-12-17"), commits: [
            try commit(1, "Add the practice run", at: "2026-12-17T15:00:00Z"),
            try commit(2, "Fix shield copy", at: "2026-12-17T19:00:00Z"),
            try commit(3, nil, at: "2026-12-17T17:00:00Z"),
            try commit(4, "Verify installation IDs", at: "2026-12-17T18:00:00Z"),
        ])
        let model = try model([record])
        XCTAssertEqual(model.recent, [
            WidgetCommit(line: "Fix shield copy", countedAt: try Counting.time("2026-12-17T19:00:00Z")),
            WidgetCommit(line: "Verify installation IDs", countedAt: try Counting.time("2026-12-17T18:00:00Z")),
            WidgetCommit(line: nil, countedAt: try Counting.time("2026-12-17T17:00:00Z")),
        ], "at most three, and a commit without a message keeps its place")
    }

    func testTheLatestCommitsAreOnlyThoseThatCount() throws {
        var settings = try Counting.settings(goal: 5)
        settings.repoSwitches["rmsy/private"] = Stamped(false, changedAt: try Counting.time("2026-12-01T00:00:00Z"))
        let record = DayRecord(day: try Counting.day("2026-12-17"), commits: [
            try commit(1, "Counts", at: "2026-12-17T15:00:00Z"),
            try commit(2, "Left out", at: "2026-12-17T19:00:00Z", repo: "rmsy/private"),
            // Pushed yesterday: it counts on Wednesday, not today.
            try commit(3, "Yesterday", at: "2026-12-16T19:00:00Z"),
        ])
        let input = WidgetInput(settings: settings, days: [record], lastLock: LockOutcome(reason: .goalNotMet))
        let model = try WidgetModel.make(input, at: try thursday(), timeZone: Counting.chicago())
        XCTAssertEqual(model.recent.map(\.line), ["Counts"])
    }

    func testNoCommitsWithoutProgressToShow() throws {
        let record = DayRecord(day: try Counting.day("2026-12-17"),
                               commits: [try commit(1, "Hidden", at: "2026-12-17T15:00:00Z")])
        XCTAssertEqual(try model([record], lock: .notSetUp).recent, [])
        XCTAssertEqual(try model([record], lock: .subscriptionEnded).recent, [])
    }

    func testADayOffKeepsItsLatestCommits() throws {
        let saturday = try Counting.time("2026-12-19T20:00:00Z")
        let record = DayRecord(day: try Counting.day("2026-12-19"),
                               commits: [try commit(1, "Weekend fix", at: "2026-12-19T19:00:00Z")])
        let model = try model([record], lock: .dayOff, at: saturday)
        XCTAssertEqual(model.recent.map(\.line), ["Weekend fix"])
    }

    // MARK: Starting fresh

    /// The markers with "Start fresh" chosen on `day`.
    private func fresh(from day: String) throws -> SyncedMarkers {
        SyncedMarkers(startFresh: Counting.stamped(try Counting.day(day)))
    }

    func testStartingFreshLeavesEarlierDaysOutOfTheStreak() throws {
        var input = WidgetInput(settings: try Counting.settings(goal: 5),
                                days: [try met("2026-12-14"), try met("2026-12-15"), try met("2026-12-16"), try today(5)],
                                lastLock: LockOutcome(reason: .goalMet))
        XCTAssertEqual(try WidgetModel.make(input, at: thursday(), timeZone: Counting.chicago()).streak, 4)

        input.syncedMarkers = try fresh(from: "2026-12-16")
        let entries = try WidgetModel.timeline(input, from: thursday(), timeZone: Counting.chicago())
        XCTAssertEqual(entries.map(\.model.streak), [2, 2], "now, and once today has closed")

        input.syncedMarkers = try fresh(from: "2026-12-17")
        XCTAssertEqual(try WidgetModel.make(input, at: thursday(), timeZone: Counting.chicago()).streak, 1)
    }

    func testTodayCountsWhenItFallsBeforeTheMarker() throws {
        // Started fresh on Friday, then flew west into Thursday.
        let input = WidgetInput(settings: try Counting.settings(goal: 5), days: [try met("2026-12-16"), try today(3)],
                                lastLock: LockOutcome(reason: .goalNotMet), syncedMarkers: try fresh(from: "2026-12-18"))
        let model = try WidgetModel.make(input, at: thursday(), timeZone: Counting.chicago())
        XCTAssertEqual(model.state, .counting(counted: 3, goal: 5))
        XCTAssertEqual(model.streak, 0)
    }

    // MARK: Reading the store

    func testReadsTheStore() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetModelTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try SharedStore(directory: directory)
        let settings = try Counting.settings(goal: 5)
        let record = try today(3)
        let markers = try fresh(from: "2026-12-16")
        try store.write { transaction in
            try transaction.write(.settings, settings)
            try transaction.write(.day(record.day), record)
            try transaction.write(.syncedMarkers, markers)
            try transaction.update(.deviceMarkers) { $0.lastLock = LockOutcome(reason: .goalNotMet) }
        }
        let input = try WidgetInput.read(from: store)
        XCTAssertEqual(input, WidgetInput(settings: settings, days: [record], lastLock: LockOutcome(reason: .goalNotMet),
                                          syncedMarkers: markers))
    }
}
