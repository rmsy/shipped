// DayRefilerTests.swift
import XCTest
@testable import SharedKit

/// Moving the day end or the time zone through `LockEnforcer.run` (#159):
/// recent commits are filed again, and the closed day the move touches is
/// worked out again. Times are in Chicago (UTC-6); the goal is 2.
final class DayRefilerTests: LockStoreTestCase {
    // MARK: Helpers

    /// A device set up with the day ending at `dayEnd`, first run at
    /// `firstRun` so closing days starts from that day.
    private func setUpDevice(dayEnd: DayEnd = .fourAM, firstRun: String) throws {
        try setUpDevice(settings: try Lock.settings(dayEnd: dayEnd))
        try run(at: firstRun)
    }

    /// Changes the day end, a minute after its last change.
    private func setDayEnd(_ dayEnd: DayEnd) throws {
        try store.update(.settings) { settings in
            settings.dayEnd = Stamped(dayEnd, changedAt: settings.dayEnd.changedAt.addingTimeInterval(60))
        }
    }

    /// Adds commits pushed straight to the default branch at `times`,
    /// numbered from `first`, to `day`'s record, as an arrival does.
    private func push(_ day: String, _ times: [String], first: Int, weight: Int = 1) throws {
        let commits = try times.enumerated().map { index, time in
            try Counting.direct(first + index, at: try Counting.time(time), weight: weight, isSquash: weight > 1)
        }
        try store.update(.day(Counting.day(day))) { $0 = DayLedger.adding(commits, to: $0) }
    }

    private func counted(_ day: String, timeZone: TimeZone? = nil) throws -> Int {
        var record = try record(day)
        record.close = nil
        return try DayProgress.counted(record, settings: try store.read(.settings),
                                       timeZone: try timeZone ?? Counting.chicago())
    }

    /// The current day end in Chicago, as a close names it.
    private func basis(_ timeZone: TimeZone? = nil) throws -> DayEndBasis {
        DayEndBasis(try store.read(.settings), timeZone: try timeZone ?? Counting.chicago())
    }

    /// Puts `day`'s close back as `close`, as when iCloud brings another
    /// device's version.
    private func sync(_ day: String, close: DayClose?, goalMetAt: Date? = nil) throws {
        try store.update(.day(Counting.day(day))) { record in
            record.close = close
            record.goalMetAt = goalMetAt
        }
    }

    private func streak(today: String) throws -> StreakSummary {
        let days = try store.dayKeys().map { try store.read(.day($0)) }
        return Streaks.summary(days: days, today: try Counting.day(today), todayMet: false,
                               countingDays: try store.read(.settings).countingDays.value)
    }

    // MARK: Earlier

    func testAnEarlierDayEndMovesACommitIntoTodayAndTheDayBeforeCanMissItsGoal() throws {
        try setUpDevice(firstRun: "2026-12-14T15:30:00Z")
        try push("2026-12-14", ["2026-12-14T15:00:00Z", "2026-12-14T16:00:00Z"], first: 1)
        // 9:00 AM on the 15th, and 2:30 AM on the 16th: both December 15's
        // by a 4:00 AM day end.
        try push("2026-12-15", ["2026-12-15T15:00:00Z", "2026-12-16T08:30:00Z"], first: 3)
        try run(at: "2026-12-16T10:00:00Z", .dayEnd)
        XCTAssertEqual(try record("2026-12-15").close?.met, true)
        XCTAssertEqual(try streak(today: "2026-12-16").current?.length, 2)

        // At noon on the 16th the day end moves to 2:00 AM.
        try setDayEnd(try Counting.dayEnd(120))
        let outcome = try run(at: "2026-12-16T18:00:00Z", .settingsChanged)

        let before = try record("2026-12-15")
        XCTAssertEqual(before.close, DayClose(goal: 2, counted: 1, kind: .counting,
                                              closedAt: try Counting.time("2026-12-16T10:00:00Z"),
                                              countedBy: try basis()))
        XCTAssertNil(before.goalMetAt)
        XCTAssertEqual(before.commits.count, 2, "nothing is removed")
        XCTAssertEqual(try counted("2026-12-16"), 1)
        XCTAssertEqual(outcome.reason, .goalNotMet)
        let streak = try streak(today: "2026-12-16")
        XCTAssertNil(streak.current)
        XCTAssertEqual(streak.ended?.endedBy, try Counting.day("2026-12-15"))
        // December 14 stays as it ended.
        XCTAssertEqual(try record("2026-12-14").close?.counted, 2)
    }

    func testRunningAgainFilesOnceAndMovingBackPutsItBack() throws {
        try setUpDevice(firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z", "2026-12-16T08:30:00Z"], first: 1)
        try run(at: "2026-12-16T10:00:00Z", .dayEnd)
        try setDayEnd(try Counting.dayEnd(120))
        try run(at: "2026-12-16T18:00:00Z", .settingsChanged)
        let refiled = (try record("2026-12-15"), try record("2026-12-16"))
        XCTAssertEqual(refiled.0.close?.counted, 1)

        try run(at: "2026-12-16T18:01:00Z", .push)
        try run(at: "2026-12-16T18:02:00Z", .backgroundRefresh)
        XCTAssertEqual(try record("2026-12-15"), refiled.0)
        XCTAssertEqual(try record("2026-12-16"), refiled.1)

        try setDayEnd(.fourAM)
        try run(at: "2026-12-16T18:03:00Z", .settingsChanged)
        XCTAssertEqual(try record("2026-12-15").close?.counted, 2)
        XCTAssertEqual(try record("2026-12-15").close?.met, true)
        XCTAssertEqual(try record("2026-12-15").goalMetAt, try Counting.time("2026-12-16T08:30:00Z"))
        XCTAssertEqual(try counted("2026-12-16"), 0)
    }

    func testAnEarlierDayEndThatStartsANewTodayClosesTheOldOneByIt() throws {
        try setUpDevice(firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z", "2026-12-16T08:30:00Z"], first: 1)
        try run(at: "2026-12-16T10:00:00Z", .dayEnd)
        // 9:00 AM on the 16th, and 2:10 AM on the 17th.
        try push("2026-12-16", ["2026-12-16T15:00:00Z", "2026-12-17T08:10:00Z"], first: 3)
        try run(at: "2026-12-17T08:20:00Z", .push)

        // At 2:30 AM on the 17th the day end moves to 2:00 AM: December 16
        // has just ended, and December 17 is today.
        try setDayEnd(try Counting.dayEnd(120))
        try run(at: "2026-12-17T08:30:00Z", .settingsChanged)

        // 2:30 AM on the 16th left December 15 for December 16.
        XCTAssertEqual(try record("2026-12-15").close?.counted, 1)
        XCTAssertEqual(try record("2026-12-15").close?.met, false)
        // December 16 closed by the new day end.
        let sixteenth = try record("2026-12-16")
        XCTAssertEqual(sixteenth.close?.counted, 2)
        XCTAssertEqual(sixteenth.goalMetAt, try Counting.time("2026-12-16T15:00:00Z"))
        XCTAssertEqual(try counted("2026-12-17"), 1)
    }

    // MARK: Later

    func testALaterDayEndMovesTodaysCommitsIntoAMissedDayBeforeAndLocksAgain() throws {
        // A 2:00 AM day end: December 16 starts at 08:00 UTC.
        try setUpDevice(dayEnd: try Counting.dayEnd(120), firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z"], first: 1)
        try run(at: "2026-12-16T08:00:00Z", .dayEnd)
        XCTAssertEqual(try record("2026-12-15").close?.met, false)
        // 2:30 and 3:00 AM on the 16th meet today's goal.
        try push("2026-12-16", ["2026-12-16T08:30:00Z", "2026-12-16T09:00:00Z"], first: 2)
        XCTAssertEqual(try run(at: "2026-12-16T15:00:00Z", .push).reason, .goalMet)
        XCTAssertNil(try streak(today: "2026-12-16").current)

        // At noon the day end moves to 4:00 AM.
        try setDayEnd(.fourAM)
        let outcome = try run(at: "2026-12-16T18:00:00Z", .settingsChanged)

        let before = try record("2026-12-15")
        XCTAssertEqual(before.close?.counted, 3)
        XCTAssertEqual(before.close?.met, true)
        XCTAssertEqual(before.goalMetAt, try Counting.time("2026-12-16T08:30:00Z"))
        XCTAssertEqual(try counted("2026-12-16"), 0)
        XCTAssertEqual(outcome.reason, .goalNotMet)
        XCTAssertEqual(shield.lastLocked, true)
        XCTAssertEqual(try streak(today: "2026-12-16").current?.length, 1)
    }

    func testASquashMovesWithItsWholeWeight() throws {
        try setUpDevice(dayEnd: try Counting.dayEnd(120), firstRun: "2026-12-15T15:30:00Z")
        try run(at: "2026-12-16T08:00:00Z", .dayEnd)
        // A squash of 3 at 3:00 AM on the 16th.
        try push("2026-12-16", ["2026-12-16T09:00:00Z"], first: 1, weight: 3)
        try setDayEnd(.fourAM)
        try run(at: "2026-12-16T18:00:00Z", .settingsChanged)
        XCTAssertEqual(try record("2026-12-15").close?.counted, 3)
        XCTAssertEqual(try record("2026-12-15").close?.met, true)
    }

    func testALaterDayEndThatTakesTodayBackIntoAClosedDayReopensIt() throws {
        // A 2:00 AM day end.
        try setUpDevice(dayEnd: try Counting.dayEnd(120), firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z"], first: 1)
        // 3:00 AM and 9:00 AM on the 16th.
        try push("2026-12-16", ["2026-12-16T09:00:00Z", "2026-12-16T15:00:00Z"], first: 2)
        try run(at: "2026-12-17T08:00:00Z", .dayEnd)
        XCTAssertEqual(try record("2026-12-16").close?.met, true)
        // 2:30 AM on the 17th.
        try push("2026-12-17", ["2026-12-17T08:30:00Z"], first: 4)

        // At 3:00 AM on the 17th the day end moves to 4:00 AM: December 16
        // is today again.
        try setDayEnd(.fourAM)
        let outcome = try run(at: "2026-12-17T09:00:00Z", .settingsChanged)

        // 3:00 AM on the 16th now belongs to December 15.
        XCTAssertEqual(try record("2026-12-15").close?.counted, 2)
        XCTAssertEqual(try record("2026-12-15").close?.met, true)
        // Today is open again and counts 9:00 AM on the 16th and 2:30 AM on
        // the 17th.
        let today = try record("2026-12-16")
        XCTAssertNil(today.close)
        XCTAssertEqual(today.goalMetAt, try Counting.time("2026-12-17T08:30:00Z"))
        XCTAssertEqual(try counted("2026-12-16"), 2)
        XCTAssertEqual(outcome.reason, .goalMet)

        // It closes again at 4:00 AM, by the new day end.
        try run(at: "2026-12-17T10:00:00Z", .dayEnd)
        XCTAssertEqual(try record("2026-12-16").close?.counted, 2)
        XCTAssertEqual(try record("2026-12-16").close?.closedAt, try Counting.time("2026-12-17T10:00:00Z"))
    }

    func testAMoveWestOfADayOpensEveryClosedDayFromTodayOn() throws {
        // Kiritimati (UTC+14) to Honolulu (UTC-10), midnight day end.
        let kiritimati = try Counting.zone("Pacific/Kiritimati")
        let honolulu = try Counting.zone("Pacific/Honolulu")
        try setUpDevice(settings: try Lock.settings(dayEnd: try Counting.dayEnd(0)))
        // December 17 in Kiritimati starts at 10:00 UTC on the 16th.
        try run(at: "2026-12-16T11:00:00Z", timeZone: kiritimati)
        try push("2026-12-17", ["2026-12-16T12:00:00Z"], first: 1)
        // December 18 there starts at 10:00 UTC on the 17th: December 17 closes.
        try run(at: "2026-12-17T11:00:00Z", .dayEnd, timeZone: kiritimati)
        XCTAssertNotNil(try record("2026-12-17").close)

        // In Honolulu it is 1:00 AM on December 17.
        try run(at: "2026-12-17T11:00:00Z", timeZone: honolulu)
        XCTAssertNil(try record("2026-12-17").close)
    }

    // MARK: Time zone

    func testATimeZoneChangeMovesTheBoundaryAcrossACommit() throws {
        let newYork = try Counting.zone("America/New_York")
        try setUpDevice(firstRun: "2026-12-15T15:30:00Z")
        // 3:30 AM in Chicago on the 16th: December 15's. In New York it is
        // 4:30 AM, December 16's.
        try push("2026-12-15", ["2026-12-15T15:00:00Z", "2026-12-16T09:30:00Z"], first: 1)
        try run(at: "2026-12-16T10:00:00Z", .dayEnd)
        XCTAssertEqual(try record("2026-12-15").close?.met, true)

        try run(at: "2026-12-16T18:00:00Z", timeZone: newYork)
        XCTAssertEqual(try record("2026-12-15").close?.counted, 1)
        XCTAssertEqual(try record("2026-12-15").close?.met, false)
        XCTAssertEqual(try counted("2026-12-16", timeZone: newYork), 1)
    }

    // MARK: Nothing to file

    func testTheFirstRunOnlyNotesTheDayEnd() throws {
        let settings = try Lock.settings(dayEnd: try Counting.dayEnd(120))
        try store.write { try $0.write(.settings, settings) }
        // Filed by a 4:00 AM day end, before any run noted one.
        try push("2026-12-15", ["2026-12-16T08:30:00Z"], first: 1)
        try run(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(try store.dayKeys(), [try Counting.day("2026-12-15")])
        XCTAssertEqual(try store.read(.dayFiling),
                       DayEndSchedule.Registered(dayEnd: try Counting.dayEnd(120), timeZone: "America/Chicago"))
    }

    func testAMoveNoCommitCrossesChangesNoDay() throws {
        try setUpDevice(firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z", "2026-12-15T16:00:00Z"], first: 1)
        try run(at: "2026-12-16T10:00:00Z", .dayEnd)
        let closed = try record("2026-12-15")
        try setDayEnd(try Counting.dayEnd(150))
        try run(at: "2026-12-16T18:00:00Z", .settingsChanged)
        var restamped = closed
        restamped.close?.countedBy = try basis()
        XCTAssertEqual(try record("2026-12-15"), restamped, "only which day end it is counted by changes")
        XCTAssertEqual(try store.dayKeys(), [try Counting.day("2026-12-15")])
    }

    // MARK: Closes from other devices

    func testADayAlreadyWorkedOutForTheNewDayEndIsNotWorkedOutAgain() throws {
        try setUpDevice(firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z", "2026-12-16T08:30:00Z"], first: 1)
        try run(at: "2026-12-16T10:00:00Z", .dayEnd)
        // Another device moved the day end to 2:00 AM and worked December 15
        // out again; iCloud brings that day before the setting.
        let twoAM = try Counting.dayEnd(120)
        let changed = try Counting.time("2026-12-16T17:59:00Z")
        let reworked = DayClose(goal: 2, counted: 1, kind: .counting,
                                closedAt: try Counting.time("2026-12-16T10:00:00Z"),
                                countedBy: DayEndBasis(dayEnd: twoAM, timeZone: "America/Chicago", changedAt: changed))
        try sync("2026-12-15", close: reworked)
        try run(at: "2026-12-16T18:00:00Z", .push)
        XCTAssertEqual(try record("2026-12-15").close, reworked, "a close from a newer setting is left alone")

        try store.update(.settings) { $0.dayEnd = Stamped(twoAM, changedAt: changed) }
        try run(at: "2026-12-16T18:01:00Z", .settingsChanged)
        XCTAssertEqual(try record("2026-12-15").close, reworked, "not taken off a second time")
        XCTAssertEqual(try counted("2026-12-16"), 1)
    }

    func testAnOlderCloseFromAnotherDeviceIsWorkedOutFromTheDayEndItNames() throws {
        // This device has run with a 2:00 AM day end all along.
        try setUpDevice(dayEnd: try Counting.dayEnd(120), firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z", "2026-12-16T08:30:00Z"], first: 1)
        try push("2026-12-16", ["2026-12-16T08:30:00Z"], first: 2)
        try run(at: "2026-12-16T18:00:00Z")
        // A device that hadn't caught up closed December 15 by its old 4:00
        // AM day end, counting 2:30 AM on the 16th, and iCloud kept it.
        let older = DayClose(goal: 2, counted: 2, kind: .counting,
                             closedAt: try Counting.time("2026-12-16T10:00:00Z"),
                             countedBy: DayEndBasis(dayEnd: .fourAM, timeZone: "America/Chicago",
                                                    changedAt: try Counting.time("2026-11-01T00:00:00Z")))
        try sync("2026-12-15", close: older, goalMetAt: try Counting.time("2026-12-16T08:30:00Z"))

        try run(at: "2026-12-16T18:05:00Z", .push)
        let reworked = try record("2026-12-15")
        XCTAssertEqual(reworked.close?.counted, 1)
        XCTAssertEqual(reworked.close?.met, false)
        XCTAssertNil(reworked.goalMetAt)
        XCTAssertEqual(reworked.close?.countedBy, try basis())
        // Once.
        try run(at: "2026-12-16T18:06:00Z", .push)
        XCTAssertEqual(try record("2026-12-15"), reworked)
    }

    func testATodaysCloseThatSyncsBackAfterALaterDayEndIsOpenedAgain() throws {
        try setUpDevice(dayEnd: try Counting.dayEnd(120), firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-16", ["2026-12-16T15:00:00Z"], first: 1)
        try run(at: "2026-12-17T08:00:00Z", .dayEnd)
        let closed = try record("2026-12-16").close
        XCTAssertNotNil(closed)
        // At 3:00 AM on the 17th the day end moves to 4:00 AM: December 16
        // is today again, and opened.
        try setDayEnd(.fourAM)
        try run(at: "2026-12-17T09:00:00Z", .settingsChanged)
        XCTAssertNil(try record("2026-12-16").close)
        // A device that hadn't caught up brings the 2:00 AM close back.
        try sync("2026-12-16", close: closed)
        try run(at: "2026-12-17T09:05:00Z", .push)
        XCTAssertNil(try record("2026-12-16").close)
    }

    func testAnOlderCloseAfterADayAlreadyWorkedOutMovesItsStartToo() throws {
        let twoAM = try Counting.dayEnd(120)
        try setUpDevice(dayEnd: twoAM, firstRun: "2026-12-15T15:30:00Z")
        try push("2026-12-15", ["2026-12-15T15:00:00Z"], first: 1)
        try run(at: "2026-12-16T08:00:00Z", .dayEnd)
        // 3:00 AM and 9:00 AM on the 16th, and 3:00 AM on the 17th, which a
        // 4:00 AM day end files into December 16.
        try push("2026-12-16", ["2026-12-16T09:00:00Z", "2026-12-16T15:00:00Z", "2026-12-17T09:00:00Z"],
                 first: 2)
        // The day end moves to 4:00 AM: 3:00 AM on the 16th counts on
        // December 15 now.
        try setDayEnd(.fourAM)
        try run(at: "2026-12-16T18:00:00Z", .settingsChanged)
        XCTAssertEqual(try record("2026-12-15").close?.counted, 2)
        // This phone is off when December 16 ends. A device still on 2:00 AM
        // closes it, counting 3:00 and 9:00 AM on the 16th, and iCloud keeps
        // that close.
        let older = DayClose(goal: 2, counted: 2, kind: .counting,
                             closedAt: try Counting.time("2026-12-17T08:00:00Z"),
                             countedBy: DayEndBasis(try Lock.settings(dayEnd: twoAM), timeZone: try Counting.chicago()))
        try sync("2026-12-16", close: older, goalMetAt: try Counting.time("2026-12-16T15:00:00Z"))

        try run(at: "2026-12-17T18:00:00Z", .appOpen)
        // 3:00 AM on the 16th left (it counts on December 15), 3:00 AM on the
        // 17th came in: still 2, and nothing counts on two days.
        let sixteenth = try record("2026-12-16")
        XCTAssertEqual(sixteenth.close?.counted, 2)
        XCTAssertEqual(sixteenth.close?.countedBy, try basis())
        XCTAssertEqual(sixteenth.goalMetAt, try Counting.time("2026-12-17T09:00:00Z"))
        XCTAssertEqual(try record("2026-12-15").close?.counted, 2)
    }
}
