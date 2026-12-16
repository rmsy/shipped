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

    func testADayIsLapsedWhenTheSubscriptionEndedBeforeIt() throws {
        let interval = try DayBoundary.interval(of: Counting.day("2026-12-14"), dayEnd: .fourAM,
                                                timeZone: Counting.chicago())
        let now = try Counting.time("2026-12-16T18:00:00Z")
        func lapsed(_ expires: String) throws -> Bool {
            SubscriptionLapse.isLapsed(interval, subscription: try state(.expired, expires: expires), now: now)
        }
        XCTAssertTrue(try lapsed("2026-12-13T00:00:00Z"))
        // Partway through the day.
        XCTAssertTrue(try lapsed("2026-12-14T20:00:00Z"))
        // After the day ended.
        XCTAssertFalse(try lapsed("2026-12-15T10:00:00Z"))
        XCTAssertFalse(SubscriptionLapse.isLapsed(interval, subscription: try Lock.active(), now: now))
    }
}
