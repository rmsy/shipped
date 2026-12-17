// PassScheduleTests.swift
import XCTest
@testable import SharedKit

final class PassScheduleTests: XCTestCase {
    private final class FakeScheduler: PassEndScheduler {
        var registered: [DateInterval] = []
        var error: Error?

        func register(start: Date, end: Date) throws {
            if let error { throw error }
            registered.append(DateInterval(start: start, end: end))
        }
    }

    private struct Refused: Error {}

    private func use(_ start: String, minutes: Int = 60) throws -> PassUse {
        let started = try Counting.time(start)
        return PassUse(week: try Counting.day("2026-12-14"), startedAt: started,
                       endsAt: started.addingTimeInterval(TimeInterval(minutes * 60)))
    }

    func testItRunsFromTheStartToTheEndRoundedUpToTheMinute() throws {
        let scheduler = FakeScheduler()
        let pass = try use("2026-12-16T18:00:27Z")
        try PassSchedule.register(pass, now: pass.startedAt, scheduler: scheduler)
        XCTAssertEqual(scheduler.registered, [DateInterval(start: pass.startedAt,
                                                           end: try Counting.time("2026-12-16T19:01:00Z"))])
    }

    func testAnEndOnTheMinuteStaysPut() throws {
        let pass = try use("2026-12-16T18:00:00Z")
        XCTAssertEqual(PassSchedule.interval(for: pass, now: pass.startedAt)?.end,
                       try Counting.time("2026-12-16T19:00:00Z"))
    }

    func testNothingIsRegisteredForAPassThatEnded() throws {
        let scheduler = FakeScheduler()
        let pass = try use("2026-12-16T18:00:00Z")
        try PassSchedule.register(pass, now: pass.endsAt, scheduler: scheduler)
        XCTAssertTrue(scheduler.registered.isEmpty)
    }

    func testTheIntervalIsNeverShorterThanScreenTimeAllows() throws {
        let short = try use("2026-12-16T18:00:00Z", minutes: 5)
        let interval = try XCTUnwrap(PassSchedule.interval(for: short, now: short.startedAt))
        XCTAssertEqual(interval.end, short.endsAt)
        XCTAssertEqual(interval.duration, PassSchedule.minimumLength)
    }

    func testAFailureReachesTheCaller() throws {
        let scheduler = FakeScheduler()
        scheduler.error = Refused()
        let pass = try use("2026-12-16T18:00:00Z")
        XCTAssertThrowsError(try PassSchedule.register(pass, now: pass.startedAt, scheduler: scheduler))
    }
}
