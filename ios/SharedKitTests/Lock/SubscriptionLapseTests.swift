// SubscriptionLapseTests.swift
import XCTest
@testable import SharedKit

final class SubscriptionLapseTests: XCTestCase {
    private func state(_ status: SubscriptionState.Status, expires: String? = nil,
                       graceEnds: String? = nil) throws -> SubscriptionState {
        SubscriptionState(status: status, expiresAt: try expires.map { try Counting.time($0) },
                          gracePeriodEndsAt: try graceEnds.map { try Counting.time($0) },
                          checkedAt: try Counting.time("2026-12-01T00:00:00Z"))
    }

    private func endedAt(_ state: SubscriptionState?, now: String = "2026-12-16T18:00:00Z") throws -> Date? {
        SubscriptionLapse.endedAt(state, now: try Counting.time(now))
    }

    func testUnknownHasNotEnded() throws {
        XCTAssertNil(try endedAt(nil))
    }

    func testTrialAndActiveWorkEvenPastTheirEnd() throws {
        // A renewal the app hasn't read yet must not unlock.
        XCTAssertNil(try endedAt(state(.trial, expires: "2026-12-10T00:00:00Z")))
        XCTAssertNil(try endedAt(state(.active, expires: "2026-12-10T00:00:00Z")))
    }

    func testGracePeriodWorksUntilItEnds() throws {
        let grace = try state(.gracePeriod, expires: "2026-12-10T00:00:00Z", graceEnds: "2026-12-26T00:00:00Z")
        XCTAssertNil(try endedAt(grace))
        XCTAssertEqual(try endedAt(grace, now: "2026-12-27T00:00:00Z"), try Counting.time("2026-12-26T00:00:00Z"))
        // With no end date it keeps working.
        XCTAssertNil(try endedAt(state(.gracePeriod), now: "2027-06-01T00:00:00Z"))
    }

    func testBillingRetryEndedWhenTheGracePeriodDid() throws {
        let retry = try state(.billingRetry, expires: "2026-12-01T00:00:00Z", graceEnds: "2026-12-07T00:00:00Z")
        XCTAssertEqual(try endedAt(retry), try Counting.time("2026-12-07T00:00:00Z"))
        XCTAssertEqual(try endedAt(state(.billingRetry, expires: "2026-12-01T00:00:00Z")),
                       try Counting.time("2026-12-01T00:00:00Z"))
    }

    func testExpiredEndedWhenItExpired() throws {
        XCTAssertEqual(try endedAt(state(.expired, expires: "2026-12-12T00:00:00Z")),
                       try Counting.time("2026-12-12T00:00:00Z"))
        XCTAssertEqual(try endedAt(state(.expired)), .distantPast)
    }

    func testAnEndDateStillAheadIsClampedToNow() throws {
        // The status says it ended; a date in the future can't change that.
        XCTAssertEqual(try endedAt(state(.expired, expires: "2027-01-01T00:00:00Z")),
                       try Counting.time("2026-12-16T18:00:00Z"))
    }

    func testNeverSubscribedHasEnded() throws {
        XCTAssertEqual(try endedAt(state(.none)), .distantPast)
    }

    private func span(_ ended: String, back: String? = nil) throws -> SubscriptionLapse.Span {
        SubscriptionLapse.Span(endedAt: try Counting.time(ended), backAt: try back.map { try Counting.time($0) })
    }

    /// In Chicago, from 10:00 UTC to 10:00 UTC the next day.
    private func december14() throws -> DayInterval {
        try DayBoundary.interval(of: Counting.day("2026-12-14"), dayEnd: .fourAM, timeZone: Counting.chicago())
    }

    func testALapseTouchesTheDaysItOverlaps() throws {
        let day = try december14()
        XCTAssertTrue(try span("2026-12-13T00:00:00Z").touches(day))
        // Ended partway through the day, and after it.
        XCTAssertTrue(try span("2026-12-14T20:00:00Z").touches(day))
        XCTAssertFalse(try span("2026-12-15T10:00:00Z").touches(day))
        // Back before the day, in it, and after it.
        XCTAssertFalse(try span("2026-12-10T00:00:00Z", back: "2026-12-14T09:59:59Z").touches(day))
        XCTAssertTrue(try span("2026-12-10T00:00:00Z", back: "2026-12-15T05:30:00Z").touches(day))
        XCTAssertTrue(try span("2026-12-10T00:00:00Z", back: "2026-12-16T00:00:00Z").touches(day))
    }

    func testTheDayTheSubscriptionCameBack() throws {
        let day = try december14()
        XCTAssertTrue(try span("2026-12-10T00:00:00Z", back: "2026-12-15T05:30:00Z").cameBack(in: day))
        XCTAssertFalse(try span("2026-12-10T00:00:00Z", back: "2026-12-15T10:00:00Z").cameBack(in: day))
        XCTAssertFalse(try span("2026-12-10T00:00:00Z").cameBack(in: day))
    }

    func testALapseIsNotedFromItsEndToItsReturn() throws {
        func next(_ last: SubscriptionLapse.Span?, _ subscription: SubscriptionState?,
                  _ now: String) throws -> SubscriptionLapse.Span? {
            SubscriptionLapse.span(after: last, subscription: subscription, now: try Counting.time(now))
        }
        let working = try Lock.active(checkedAt: "2026-12-16T12:00:00Z")
        XCTAssertNil(try next(nil, nil, "2026-12-16T18:00:00Z"))
        XCTAssertNil(try next(nil, working, "2026-12-16T18:00:00Z"))

        let running = try next(nil, state(.expired, expires: "2026-12-12T00:00:00Z"), "2026-12-13T00:00:00Z")
        XCTAssertEqual(running, try span("2026-12-12T00:00:00Z"))
        // It keeps its start, and an unknown state changes nothing.
        XCTAssertEqual(try next(running, state(.expired, expires: "2026-12-14T00:00:00Z"), "2026-12-15T00:00:00Z"),
                       running)
        XCTAssertEqual(try next(running, nil, "2026-12-15T00:00:00Z"), running)

        // Back when the state was read, however late the run; then it stays.
        let over = try next(running, working, "2026-12-18T18:00:00Z")
        XCTAssertEqual(over, try span("2026-12-12T00:00:00Z", back: "2026-12-16T12:00:00Z"))
        XCTAssertEqual(try next(over, Lock.active(checkedAt: "2027-01-10T00:00:00Z"), "2027-01-10T00:00:00Z"), over)

        // The next lapse replaces it.
        XCTAssertEqual(try next(over, state(.expired, expires: "2027-02-10T00:00:00Z"), "2027-02-11T00:00:00Z"),
                       try span("2027-02-10T00:00:00Z"))
    }
}
