// LateArrivalTests.swift
import XCTest
@testable import SharedKit

/// Commits the Worker received before a day ended that reach the phone
/// after the day closed (#565). December 15, 2026 ends at 4:00 AM in
/// Chicago on the 16th (10:00 UTC), and the goal is 2.
final class LateArrivalTests: IngestTestCase {
    /// 11:50 PM and 11:51 PM in Chicago on December 15.
    private func eveningCommits() throws -> [WireCommit] {
        try [wire(1, at: "2026-12-16T05:50:00Z"), wire(2, at: "2026-12-16T05:51:00Z")]
    }

    @discardableResult
    private func lock(_ trigger: LockEnforcer.Trigger, at time: String) throws -> LockOutcome {
        try LockEnforcer.run(trigger, store: store, now: Counting.time(time), timeZone: chicago, shield: shield,
                             scheduler: scheduler)
    }

    /// The lock runs on December 15, then the day-end callback closes the
    /// day with the phone unreachable.
    private func closeTheFifteenth() throws {
        try lock(.appOpen, at: "2026-12-15T15:00:00Z")
        try lock(.dayEnd, at: "2026-12-16T10:00:00Z")
    }

    private func streak() throws -> StreakSummary {
        let days = try store.dayKeys().map { try store.read(.day($0)) }
        return Streaks.summary(days: days, today: try Counting.day("2026-12-16"), todayMet: false,
                               countingDays: try store.read(.settings).countingDays.value)
    }

    // MARK: Received in time, delivered late

    func testALatePushMeetsTheDayItWasReceivedIn() throws {
        try closeTheFifteenth()
        let missed = try XCTUnwrap(record("2026-12-15").close)
        XCTAssertFalse(missed.met)

        try push(PushPayload(commits: eveningCommits()), at: "2026-12-16T14:00:00Z")

        let day = try record("2026-12-15")
        var met = missed
        met.counted = 2
        XCTAssertEqual(day.close, met, "only the count changes")
        XCTAssertEqual(day.close?.met, true)
        XCTAssertEqual(day.goalMetAt, try Counting.time("2026-12-16T05:51:00Z"))
        XCTAssertEqual(try counted("2026-12-15"), 2)
        XCTAssertEqual(try counted("2026-12-16"), 0, "today gains nothing")
    }

    func testALateCatchUpMeetsTheDayAndKeepsTheStreak() async throws {
        // December 14 was met.
        var monday = try Lock.record("2026-12-14", commits: 2, at: "2026-12-14T15:00:00Z")
        monday = try DayProgress.closeDay(monday, settings: store.read(.settings), timeZone: chicago,
                                          closedAt: Counting.time("2026-12-15T10:00:00Z"), subscriptionLapsed: false)
        try store.write { try $0.write(.day(monday.day), monday) }
        try closeTheFifteenth()
        XCTAssertNil(try streak().current)
        XCTAssertEqual(try streak().ended?.endedBy, try Counting.day("2026-12-15"))

        let outcome = try await catchUp(at: "2026-12-16T14:00:00Z",
                                        answer: log(eveningCommits(), asOf: "2026-12-16T14:00:00Z"))

        XCTAssertEqual(outcome, .added)
        XCTAssertEqual(try record("2026-12-15").close?.met, true)
        XCTAssertEqual(try streak().current?.length, 2)
        XCTAssertNil(try streak().ended)
    }

    func testOneLateCommitOfTwoLeavesTheDayMissedWithItsCount() throws {
        try closeTheFifteenth()
        try push(PushPayload(commits: [try wire(1, at: "2026-12-16T05:50:00Z")]), at: "2026-12-16T14:00:00Z")
        XCTAssertEqual(try record("2026-12-15").close?.counted, 1)
        XCTAssertEqual(try record("2026-12-15").close?.met, false)
        XCTAssertNil(try record("2026-12-15").goalMetAt)

        // The second arrives later still.
        try push(PushPayload(commits: [try wire(2, at: "2026-12-16T05:51:00Z")]), at: "2026-12-16T15:00:00Z")
        XCTAssertEqual(try record("2026-12-15").close?.met, true)
    }

    func testALateWeightCountsForTheDifference() async throws {
        try lock(.appOpen, at: "2026-12-15T15:00:00Z")
        try push(PushPayload(commits: [try wire(1, at: "2026-12-15T20:00:00Z")]), at: "2026-12-15T20:00:05Z")
        try lock(.dayEnd, at: "2026-12-16T10:00:00Z")
        XCTAssertEqual(try record("2026-12-15").close?.counted, 1)

        // It was a squash of three commits, which the log knows.
        try await catchUp(at: "2026-12-16T14:00:00Z",
                          answer: log([wire(1, at: "2026-12-15T20:00:00Z", weight: 3)], asOf: "2026-12-16T14:00:00Z"))
        XCTAssertEqual(try record("2026-12-15").close?.counted, 3)
        XCTAssertEqual(try record("2026-12-15").goalMetAt, try Counting.time("2026-12-15T20:00:00Z"))
    }

    // MARK: Never a day that was missed

    func testACommitReceivedAMinuteAfterTheDayEndedLeavesItMissed() throws {
        try closeTheFifteenth()
        let closed = try record("2026-12-15")

        let afterTheEnd = try [wire(1, at: "2026-12-16T10:01:00Z"), wire(2, at: "2026-12-16T10:01:00Z")]
        try push(PushPayload(commits: afterTheEnd), at: "2026-12-16T14:00:00Z")

        XCTAssertEqual(try record("2026-12-15"), closed)
        XCTAssertEqual(try counted("2026-12-16"), 2, "they count today")
    }

    func testACommitPushedInTimeThatLandedAfterTheDayEndedLeavesItMissed() throws {
        try closeTheFifteenth()
        // Pushed to a branch at 11:50 PM, merged the next afternoon:
        // "Default branch only" counts it where it landed.
        var commit = try wire(1, at: "2026-12-16T05:50:00Z", weight: 2)
        commit.branch = "feature"
        commit.landedAt = try Counting.time("2026-12-16T20:00:00Z")
        try push(PushPayload(commits: [commit]), at: "2026-12-16T20:00:05Z")

        XCTAssertEqual(try record("2026-12-15").commits.count, 1, "kept on the day it was pushed")
        XCTAssertEqual(try record("2026-12-15").close?.counted, 0)
        XCTAssertEqual(try record("2026-12-15").close?.met, false)
        XCTAssertEqual(try counted("2026-12-16"), 2)
    }

    func testACommitTheCloseCountedIsNotCountedAgain() async throws {
        try lock(.appOpen, at: "2026-12-15T15:00:00Z")
        let onTime = try wire(1, at: "2026-12-15T20:00:00Z")
        try push(PushPayload(commits: [onTime]), at: "2026-12-15T20:00:05Z")
        try lock(.dayEnd, at: "2026-12-16T10:00:00Z")
        let closed = try record("2026-12-15")
        XCTAssertEqual(closed.close?.counted, 1)

        // The morning's catch-up brings the same row again, and so does a push.
        let outcome = try await catchUp(at: "2026-12-16T14:00:00Z", answer: log([onTime], asOf: "2026-12-16T14:00:00Z"))
        try push(PushPayload(commits: [onTime]), at: "2026-12-16T14:05:00Z")

        XCTAssertEqual(outcome, .nothingNew)
        XCTAssertEqual(try record("2026-12-15"), closed)
    }

    func testALateCommitTheFiltersLeaveOutDoesNotCount() throws {
        try store.update(.settings) { $0.repoSwitches["rmsy/shipped"] = Counting.stamped(false) }
        try closeTheFifteenth()
        try push(PushPayload(commits: eveningCommits()), at: "2026-12-16T14:00:00Z")
        XCTAssertEqual(try record("2026-12-15").close?.counted, 0)
        XCTAssertEqual(try record("2026-12-15").close?.met, false)
    }

    func testCommitsThatDidNotComeFromTheWorkerNeverChangeAClose() throws {
        try closeTheFifteenth()
        let closed = try XCTUnwrap(record("2026-12-15").close)

        // As the gap fill takes them in: their times can be commit dates.
        try Arrival.take(Arrival.Contents(commits: eveningCommits()), store: store,
                         now: Counting.time("2026-12-16T14:00:00Z"), timeZone: chicago)

        XCTAssertEqual(try record("2026-12-15").commits.count, 2)
        XCTAssertEqual(try record("2026-12-15").close, closed)
        XCTAssertNil(try record("2026-12-15").goalMetAt)
    }

    // MARK: A day off, a met day

    func testADayOffGainsTheCommitsAndStaysADayOff() throws {
        // December 15 is a Tuesday.
        let days = try XCTUnwrap(CountingDays(Set(Weekday.allCases).subtracting([.tuesday])))
        try store.update(.settings) { $0.countingDays = Counting.stamped(days) }
        try closeTheFifteenth()
        XCTAssertEqual(try record("2026-12-15").close?.kind, .dayOff)

        try push(PushPayload(commits: eveningCommits()), at: "2026-12-16T14:00:00Z")

        let close = try XCTUnwrap(record("2026-12-15").close)
        XCTAssertEqual(close.kind, .dayOff)
        XCTAssertEqual(close.counted, 2)
        XCTAssertFalse(close.met)
        XCTAssertNil(try record("2026-12-15").goalMetAt)
    }

    func testADayAlreadyMetStaysMetWithItsEarlierTime() throws {
        try lock(.appOpen, at: "2026-12-15T15:00:00Z")
        let onTime = try [wire(1, at: "2026-12-15T20:00:00Z"), wire(2, at: "2026-12-15T22:00:00Z")]
        try push(PushPayload(commits: onTime), at: "2026-12-15T22:00:05Z")
        try lock(.dayEnd, at: "2026-12-16T10:00:00Z")
        XCTAssertEqual(try record("2026-12-15").goalMetAt, try Counting.time("2026-12-15T22:00:00Z"))

        // Received between the two, delivered the next day.
        try push(PushPayload(commits: [try wire(3, at: "2026-12-15T21:00:00Z")]), at: "2026-12-16T14:00:00Z")

        let day = try record("2026-12-15")
        XCTAssertEqual(day.close?.counted, 3)
        XCTAssertEqual(day.close?.met, true)
        XCTAssertEqual(day.goalMetAt, try Counting.time("2026-12-15T21:00:00Z"))
    }

    // MARK: Whatever order the devices sync in

    func testCommitsICloudBroughtFirstCountOnceTheWorkerDeliversThem() async throws {
        try closeTheFifteenth()
        // Another device had them in time and never closed the day; iCloud
        // merges its day in before this phone's catch-up answers.
        let theirs = DayLedger.adding(try eveningCommits().map(CommitRecord.init(wire:)),
                                      to: DayRecord(day: try Counting.day("2026-12-15")))
        try store.update(.day(theirs.day)) { $0 = try Merge.days($0, theirs) }
        XCTAssertEqual(try record("2026-12-15").close?.met, false, "a merge never changes a close")

        let answer = try log(eveningCommits(), asOf: "2026-12-16T14:00:00Z")
        try await catchUp(at: "2026-12-16T14:00:00Z", answer: answer)

        let met = try record("2026-12-15")
        XCTAssertEqual(met.close?.counted, 2)
        XCTAssertEqual(met.close?.met, true)
        XCTAssertEqual(met.goalMetAt, try Counting.time("2026-12-16T05:51:00Z"))

        // Delivered again, they add nothing.
        try await catchUp(at: "2026-12-16T15:00:00Z", answer: answer)
        try push(PushPayload(commits: eveningCommits()), at: "2026-12-16T15:05:00Z")
        XCTAssertEqual(try record("2026-12-15"), met)
    }

    func testCommitsReadFromGitHubDoNotCountWhenTheWorkerDeliversOthersAgain() async throws {
        try lock(.appOpen, at: "2026-12-15T15:00:00Z")
        let onTime = try wire(1, at: "2026-12-15T20:00:00Z")
        try push(PushPayload(commits: [onTime]), at: "2026-12-15T20:00:05Z")
        try lock(.dayEnd, at: "2026-12-16T10:00:00Z")
        // The gap fill adds a commit with a time inside the closed day.
        try Arrival.take(Arrival.Contents(commits: [try wire(2, at: "2026-12-16T05:50:00Z")]), store: store,
                         now: Counting.time("2026-12-16T14:00:00Z"), timeZone: chicago)
        let closed = try record("2026-12-15")
        XCTAssertEqual(closed.close?.counted, 1)

        // The log answers with all 7 days again.
        try await catchUp(at: "2026-12-16T15:00:00Z", answer: log([onTime], asOf: "2026-12-16T15:00:00Z"))
        XCTAssertEqual(try record("2026-12-15"), closed)
    }

    // MARK: A cold launch

    func testADayALaunchClosedBeforeItsCommitsArrivedIsMetOnceTheyDo() async throws {
        try lock(.appOpen, at: "2026-12-15T15:00:00Z")

        // The phone was off when the day ended. The launch decides the lock
        // before anything can be fetched, and closes the day as missed.
        try lock(.appOpen, at: "2026-12-16T14:00:00Z")
        XCTAssertEqual(try record("2026-12-15").close?.met, false)

        try await catchUp(at: "2026-12-16T14:00:01Z", answer: log(eveningCommits(), asOf: "2026-12-16T14:00:01Z"))

        XCTAssertEqual(try record("2026-12-15").close?.met, true)
        XCTAssertEqual(shield.lastLocked, true, "yesterday's commits don't open today")
    }

    // MARK: Widgets

    func testALateArrivalReloadsTheWidgets() throws {
        try closeTheFifteenth()
        let reloads = Reloads()
        let now = try Counting.time("2026-12-16T14:00:00Z"), zone: TimeZone = chicago
        WidgetRefresh.install(on: store, now: { now }, timeZone: { zone }, reload: { reloads.add() })
        try lock(.appOpen, at: "2026-12-16T13:59:00Z")
        let before = reloads.count

        try push(PushPayload(commits: eveningCommits()), at: "2026-12-16T14:00:00Z")

        XCTAssertGreaterThan(reloads.count, before, "the streak on the widget counts the day again")
    }
}

/// Counts widget reloads.
private final class Reloads: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func add() { lock.withLock { value += 1 } }
}
