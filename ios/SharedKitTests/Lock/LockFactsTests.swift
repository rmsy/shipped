import XCTest
@testable import SharedKit

/// `LockFacts`: what goes into the lock decision, and that asking first what
/// a change would do gives the answer the run gives once it is saved.
final class LockFactsTests: LockStoreTestCase {
    private func facts(settings: UserSettings? = nil) throws -> LockFacts {
        LockFacts(settings: try settings ?? store.read(.settings), subscription: try store.read(.subscription),
                  device: try store.read(.deviceSetup), passUses: try store.read(.passUses),
                  setupFinished: try store.read(.lockState).setupFinishedAt != nil, readPicks: shield.read)
    }

    private func push(_ day: String, _ times: [String], first: Int) throws {
        let commits = try times.enumerated().map { index, time in
            try Counting.direct(first + index, at: Counting.time(time))
        }
        try store.update(.day(Counting.day(day))) { $0 = DayLedger.adding(commits, to: $0) }
    }

    /// Asks what the change would do, then saves it and runs: both answers
    /// are `reason`.
    private func check(_ reason: LockReason, at time: String, file: StaticString = #filePath, line: UInt = #line,
                       change: (inout UserSettings) -> Void = { _ in }) throws {
        let now = try Counting.time(time)
        let current = try store.read(.settings)
        var changed = current
        change(&changed)
        let days = try store.dayKeys().map { try store.read(.day($0)) }
        let asked = try facts(settings: changed).outcome(days: days, filedBy: current.dayEnd.value, now: now,
                                                         timeZone: Counting.chicago())
        try store.write { try $0.write(.settings, changed) }
        XCTAssertEqual(asked, try run(at: time, .settingsChanged), file: file, line: line)
        XCTAssertEqual(asked.reason, reason, file: file, line: line)
    }

    // MARK: The input

    func testTheInputHoldsWhatTheStoreHolds() throws {
        try setUpDevice()
        try push("2026-12-16", ["2026-12-16T15:00:00Z"], first: 1)
        let now = try Counting.time("2026-12-16T18:00:00Z")
        let input = try facts().input(now: now, timeZone: Counting.chicago()) { try store.read(.day($0)) }
        XCTAssertEqual(input.now, now)
        XCTAssertEqual(input.device, try store.read(.deviceSetup))
        XCTAssertTrue(input.appsReadable)
        XCTAssertEqual(input.settings, try store.read(.settings))
        XCTAssertEqual(input.today, try record("2026-12-16"))
        XCTAssertEqual(input.subscription, try Lock.active())
    }

    func testEmptyPicksAreLeftOutAndUnreadableOnesKept() throws {
        try setUpDevice()
        shield.reading = .empty
        XCTAssertNil(try facts().device.appSelection)
        XCTAssertTrue(try facts().appsReadable)
        shield.reading = .unreadable
        XCTAssertEqual(try facts().device.appSelection, Lock.picks)
        XCTAssertFalse(try facts().appsReadable)
    }

    // MARK: Asking first

    func testRaisingAMetGoal() throws {
        try setUpDevice()
        try push("2026-12-16", ["2026-12-16T15:00:00Z", "2026-12-16T16:00:00Z"], first: 1)
        try check(.goalMet, at: "2026-12-16T18:00:00Z")
        try check(.goalNotMet, at: "2026-12-16T18:01:00Z") { $0.goal = Counting.stamped(3) }
    }

    func testPicksThatReadBackEmpty() throws {
        try setUpDevice()
        shield.reading = .empty
        try check(.notSetUp, at: "2026-12-16T18:00:00Z") { $0.goal = Counting.stamped(3) }
    }

    func testPicksThatCantBeRead() throws {
        try setUpDevice()
        shield.reading = .unreadable
        try check(.appsUnreadable, at: "2026-12-16T18:00:00Z") { $0.goal = Counting.stamped(3) }
    }

    func testSetupNotFinished() throws {
        try setUpDevice()
        try store.update(.lockState) { $0.setupFinishedAt = nil }
        try check(.notSetUp, at: "2026-12-16T18:00:00Z") { $0.goal = Counting.stamped(3) }
    }

    func testADayThatEndedWithoutAClose() throws {
        try setUpDevice()
        try push("2026-12-16", ["2026-12-16T15:00:00Z", "2026-12-16T16:00:00Z"], first: 1)
        try check(.goalMet, at: "2026-12-16T18:00:00Z")
        // The 16th ended and nothing ran since.
        try check(.goalNotMet, at: "2026-12-17T15:00:00Z") { $0.goal = Counting.stamped(1) }
        XCTAssertNotNil(try record("2026-12-16").close)
    }

    // MARK: Moving the day end

    func testAnEarlierDayEndTakesCommitsPastItIntoTheNewToday() throws {
        try setUpDevice(settings: Lock.settings(goal: 1))
        // 9:00 AM on the 16th, and 1:30 AM on the 17th.
        try push("2026-12-16", ["2026-12-16T15:00:00Z", "2026-12-17T07:30:00Z"], first: 1)
        try check(.goalMet, at: "2026-12-17T08:00:00Z")
        // At 2:00 AM the day end moves to 1:00 AM: it is the 17th, whose
        // one commit meets the goal.
        let oneAM = try Counting.dayEnd(60)
        try check(.goalMet, at: "2026-12-17T08:00:00Z") { $0.dayEnd = Counting.stamped(oneAM) }
        XCTAssertEqual(try record("2026-12-17").commits.count, 1)
    }

    func testALaterDayEndTakesTodaysCommitsBack() throws {
        try setUpDevice(settings: Lock.settings(dayEnd: Counting.dayEnd(120)))
        try run(at: "2026-12-15T18:00:00Z")
        // 2:30 and 3:00 AM on the 16th meet its goal.
        try push("2026-12-16", ["2026-12-16T08:30:00Z", "2026-12-16T09:00:00Z"], first: 1)
        try check(.goalMet, at: "2026-12-16T18:00:00Z")
        try check(.goalNotMet, at: "2026-12-16T18:01:00Z") { $0.dayEnd = Counting.stamped(.fourAM) }
    }

    func testALaterDayEndOpensAClosedDayAgain() throws {
        try setUpDevice()
        try push("2026-12-16", ["2026-12-16T15:00:00Z"], first: 1)
        try run(at: "2026-12-16T18:00:00Z")
        // The 16th closed at 4:00 AM a commit short; one more at 4:30 AM.
        try run(at: "2026-12-17T10:00:00Z", .dayEnd)
        try push("2026-12-17", ["2026-12-17T10:30:00Z"], first: 2)
        try check(.goalNotMet, at: "2026-12-17T10:45:00Z")
        let sixAM = try Counting.dayEnd(360)
        try check(.goalMet, at: "2026-12-17T10:45:00Z") { $0.dayEnd = Counting.stamped(sixAM) }
        XCTAssertNil(try record("2026-12-16").close)
    }
}
