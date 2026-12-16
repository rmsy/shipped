// LockEnforcerTests.swift
import XCTest
@testable import SharedKit

/// `LockEnforcer.run` over a store in a temporary folder, with a fake shield
/// and scheduler. Real shielding is checked on a device (#134).
final class LockEnforcerTests: StoreTestCase {
    private var store: SharedStore!
    private let shield = FakeShield()
    private let scheduler = FakeScheduler()

    override func setUpWithError() throws {
        try super.setUpWithError()
        store = try makeStore()
    }

    /// A device set up with Isaac's account and an active subscription.
    private func setUpDevice(settings: UserSettings? = nil, subscription: SubscriptionState? = nil) throws {
        let settings = try settings ?? Lock.settings()
        let subscription = try subscription ?? Lock.active()
        try store.write { transaction in
            try transaction.write(.settings, settings)
            try transaction.update(.deviceSetup) { device in
                device.screenTimeAllowed = true
                device.appSelection = Lock.picks
            }
            try transaction.write(.subscription, subscription)
        }
        try LockEnforcer.finishSetup(store: store, at: Counting.time("2026-11-01T00:00:00Z"))
    }

    @discardableResult
    private func run(at time: String, _ trigger: LockEnforcer.Trigger = .appOpen,
                     timeZone: TimeZone? = nil) throws -> LockOutcome {
        try LockEnforcer.run(trigger, store: store, now: try Counting.time(time),
                             timeZone: try timeZone ?? Counting.chicago(), shield: shield, scheduler: scheduler)
    }

    private func record(_ day: String) throws -> DayRecord {
        try store.read(.day(Counting.day(day)))
    }

    private func add(_ record: DayRecord) throws {
        try store.write { try $0.write(.day(record.day), record) }
    }

    // MARK: Applying the decision

    func testLocksAndSavesTheOutcome() throws {
        try setUpDevice()
        let outcome = try run(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(outcome.reason, .goalNotMet)
        XCTAssertEqual(shield.lastLocked, true)
        XCTAssertEqual(shield.applied.last?.picks, Lock.picks)
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock, outcome)
    }

    func testUnlocksOnceTheGoalIsMet() throws {
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        try add(Lock.record("2026-12-16", commits: 2, at: "2026-12-16T18:30:00Z"))
        let outcome = try run(at: "2026-12-16T18:31:00Z", .push)
        XCTAssertEqual(outcome.reason, .goalMet)
        XCTAssertEqual(shield.lastLocked, false)
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock, outcome)
    }

    func testRaisingTheGoalAfterItWasMetLocksAgain() throws {
        try setUpDevice()
        try add(Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z"))
        XCTAssertEqual(try run(at: "2026-12-16T18:00:00Z").reason, .goalMet)
        try store.update(.settings) { $0.goal = Counting.stamped(3) }
        XCTAssertEqual(try run(at: "2026-12-16T18:01:00Z", .settingsChanged).reason, .goalNotMet)
        XCTAssertEqual(shield.lastLocked, true)
    }

    func testRunningTwiceAppliesTheSameState() throws {
        try setUpDevice()
        let first = try run(at: "2026-12-16T18:00:00Z")
        let second = try run(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(first, second)
        XCTAssertEqual(shield.applied.map(\.locked), [true, true])
    }

    func testDaysBeforeSetupAreNotClosed() throws {
        try add(Lock.record("2026-12-14", commits: 1, at: "2026-12-14T15:00:00Z"))
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        XCTAssertNil(try record("2026-12-14").close)
        try run(at: "2026-12-17T10:00:00Z", .dayEnd)
        XCTAssertNotNil(try record("2026-12-16").close)
        XCTAssertNil(try record("2026-12-14").close)
    }

    func testNotSetUpClearsTheShieldAndClosesNothing() throws {
        // A day from before setup, never closed.
        try add(Lock.record("2026-12-15", commits: 1, at: "2026-12-15T15:00:00Z"))
        let outcome = try run(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(outcome.reason, .notSetUp)
        XCTAssertEqual(shield.lastLocked, false)
        XCTAssertNil(try record("2026-12-15").close)
        XCTAssertEqual(try store.dayKeys(), [try Counting.day("2026-12-15")])
    }

    func testNothingLocksOrClosesUntilOnboardingFinishes() throws {
        // Picks and an account, but onboarding is still on its last steps.
        let settings = try Lock.settings()
        try store.write { transaction in
            try transaction.write(.settings, settings)
            try transaction.update(.deviceSetup) { device in
                device.screenTimeAllowed = true
                device.appSelection = Lock.picks
            }
            try transaction.write(.subscription, try Lock.active())
        }
        try add(Lock.record("2026-12-15", commits: 1, at: "2026-12-15T15:00:00Z"))
        XCTAssertEqual(try run(at: "2026-12-16T18:00:00Z").reason, .notSetUp)
        XCTAssertEqual(shield.lastLocked, false)
        XCTAssertNil(try record("2026-12-15").close)

        try LockEnforcer.finishSetup(store: store, at: Counting.time("2026-12-16T18:10:00Z"))
        XCTAssertEqual(try run(at: "2026-12-16T18:11:00Z", .settingsChanged).reason, .goalNotMet)
        XCTAssertEqual(shield.lastLocked, true)
        // Days before setup finished stay as they were.
        XCTAssertNil(try record("2026-12-15").close)
    }

    func testFinishingSetupAgainKeepsTheFirstTime() throws {
        try LockEnforcer.finishSetup(store: store, at: Counting.time("2026-12-16T18:00:00Z"))
        try LockEnforcer.finishSetup(store: store, at: Counting.time("2026-12-17T18:00:00Z"))
        XCTAssertEqual(try store.read(.lockState).setupFinishedAt, try Counting.time("2026-12-16T18:00:00Z"))
    }

    func testEmptyPicksAreNotSetUp() throws {
        try setUpDevice()
        shield.reading = .empty
        XCTAssertEqual(try run(at: "2026-12-16T18:00:00Z").reason, .notSetUp)
        XCTAssertEqual(shield.lastLocked, false)
    }

    func testUnreadablePicksUnlock() throws {
        try setUpDevice()
        shield.reading = .unreadable
        XCTAssertEqual(try run(at: "2026-12-16T18:00:00Z").reason, .appsUnreadable)
        XCTAssertEqual(shield.lastLocked, false)
    }

    // MARK: Closing days

    func testDaysWithNoCommitsAfterSetupAreClosed() throws {
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(try store.dayKeys(), [])
        // Nothing is pushed for two days.
        try run(at: "2026-12-18T15:00:00Z")
        XCTAssertEqual(try store.dayKeys().map(\.rawValue), ["2026-12-16", "2026-12-17"])
        XCTAssertEqual(try record("2026-12-16").close?.kind, .counting)
        XCTAssertEqual(try record("2026-12-17").close?.met, false)
    }

    func testTheDayEndCallbackClosesYesterday() throws {
        try setUpDevice()
        try add(Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z"))
        try run(at: "2026-12-16T18:00:00Z")
        let outcome = try run(at: "2026-12-17T10:00:00Z", .dayEnd)
        XCTAssertEqual(outcome.reason, .goalNotMet)
        let close = try XCTUnwrap(record("2026-12-16").close)
        XCTAssertEqual(close, DayClose(goal: 2, counted: 2, kind: .counting,
                                       closedAt: try Counting.time("2026-12-17T10:00:00Z")))
        XCTAssertTrue(close.met)
    }

    func testAMissedDayEndCallbackIsCaughtByTheNextRun() throws {
        try setUpDevice()
        try add(Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z"))
        try run(at: "2026-12-16T18:00:00Z")
        // The day-end callback never fired; the app opens mid-morning.
        let outcome = try run(at: "2026-12-17T15:00:00Z", .appOpen)
        XCTAssertEqual(outcome.reason, .goalNotMet)
        XCTAssertEqual(shield.lastLocked, true)
        XCTAssertEqual(try record("2026-12-16").close?.met, true)
        XCTAssertNil(try record("2026-12-17").close)
    }

    func testAClosedDayIsNeverClosedAgain() throws {
        try setUpDevice()
        try add(Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z"))
        try run(at: "2026-12-17T10:00:00Z", .dayEnd)
        let closed = try record("2026-12-16")
        // A higher goal later never rewrites how the day ended.
        try store.update(.settings) { $0.goal = Counting.stamped(5) }
        try run(at: "2026-12-17T11:00:00Z")
        XCTAssertEqual(try record("2026-12-16"), closed)
    }

    func testSeveralMissedCallbacksWithALapseCloseEveryDayAndKeepTheStreak() throws {
        // Weekdays count. Met on Monday the 14th and Tuesday the 15th.
        let settings = try Lock.settings(countingDays: [.monday, .tuesday, .wednesday, .thursday, .friday])
        try setUpDevice(settings: settings)
        try add(Lock.record("2026-12-14", commits: 2, at: "2026-12-14T15:00:00Z"))
        try run(at: "2026-12-14T18:00:00Z")
        try add(Lock.record("2026-12-15", commits: 2, at: "2026-12-15T15:00:00Z"))
        try run(at: "2026-12-15T18:00:00Z")

        // The phone is off from then on, and the subscription ends on
        // Thursday the 17th at noon in Chicago.
        try store.write { transaction in
            try transaction.write(.subscription, SubscriptionState(
                status: .expired, expiresAt: try Counting.time("2026-12-17T18:00:00Z"),
                checkedAt: try Counting.time("2026-12-17T18:00:00Z")
            ))
        }
        let outcome = try run(at: "2026-12-22T15:00:00Z", .backgroundRefresh)
        XCTAssertEqual(outcome.reason, .subscriptionEnded)

        let closedAt = try Counting.time("2026-12-22T15:00:00Z")
        let expected: [(String, DayKind, Int)] = [
            ("2026-12-15", .counting, 2), // Tuesday, met
            ("2026-12-16", .counting, 0), // Wednesday, before the lapse: missed
            ("2026-12-17", .lapsed, 0), // Thursday, lapsed partway through
            ("2026-12-18", .lapsed, 0), // Friday
            ("2026-12-19", .dayOff, 0), // Saturday
            ("2026-12-20", .dayOff, 0), // Sunday
            ("2026-12-21", .lapsed, 0), // Monday
        ]
        for (day, kind, counted) in expected {
            let close = try XCTUnwrap(record(day).close, day)
            XCTAssertEqual(close.kind, kind, day)
            XCTAssertEqual(close.counted, counted, day)
            XCTAssertEqual(close.goal, 2, day)
            if day != "2026-12-15" { XCTAssertEqual(close.closedAt, closedAt, day) }
        }
        XCTAssertNil(try record("2026-12-22").close)

        // The streak of two ended on the missed Wednesday; the lapsed days
        // and the weekend neither add to it nor break it again.
        let days = try store.days(in: try Counting.day("2026-12-01")...(try Counting.day("2026-12-31")))
        let summary = Streaks.summary(days: days, today: try Counting.day("2026-12-22"), todayMet: false,
                                      countingDays: settings.countingDays.value)
        XCTAssertNil(summary.current)
        XCTAssertEqual(summary.longest?.length, 2)
        XCTAssertEqual(summary.ended?.streak.last, try Counting.day("2026-12-15"))
        XCTAssertEqual(summary.ended?.endedBy, try Counting.day("2026-12-16"))
    }

    func testALapseDoesNotBreakAStreak() throws {
        let settings = try Lock.settings()
        try setUpDevice(settings: settings)
        try add(Lock.record("2026-12-14", commits: 2, at: "2026-12-14T15:00:00Z"))
        try run(at: "2026-12-14T18:00:00Z")
        // Lapsed from 5:00 AM on the 15th to the 17th, then renewed and met
        // on the 18th.
        try store.write { transaction in
            try transaction.write(.subscription, SubscriptionState(
                status: .expired, expiresAt: try Counting.time("2026-12-15T11:00:00Z"),
                checkedAt: try Counting.time("2026-12-15T11:00:00Z")
            ))
        }
        try run(at: "2026-12-18T11:00:00Z")
        for day in ["2026-12-15", "2026-12-16", "2026-12-17"] {
            XCTAssertEqual(try record(day).close?.kind, .lapsed, day)
        }
        try store.write { try $0.write(.subscription, try Lock.active()) }
        try add(Lock.record("2026-12-18", commits: 2, at: "2026-12-18T15:00:00Z"))
        try run(at: "2026-12-19T10:00:00Z", .dayEnd)

        let days = try store.days(in: try Counting.day("2026-12-01")...(try Counting.day("2026-12-31")))
        let summary = Streaks.summary(days: days, today: try Counting.day("2026-12-19"), todayMet: false,
                                      countingDays: settings.countingDays.value)
        XCTAssertEqual(summary.current?.length, 2)
    }

    func testClosingStopsAtStartFresh() throws {
        try setUpDevice()
        try add(Lock.record("2026-12-01", commits: 1, at: "2026-12-01T15:00:00Z"))
        try run(at: "2026-12-01T18:00:00Z")
        let fresh: DayKey? = try Counting.day("2026-12-14")
        try store.update(.syncedMarkers) { $0.startFresh = Counting.stamped(fresh) }
        try run(at: "2026-12-16T18:00:00Z")
        XCTAssertNil(try record("2026-12-01").close)
        XCTAssertEqual(try store.dayKeys().map(\.rawValue), ["2026-12-01", "2026-12-14", "2026-12-15"])
        XCTAssertNotNil(try record("2026-12-14").close)
        XCTAssertNotNil(try record("2026-12-15").close)
    }

    func testALongGapIsClosedOverSeveralRuns() throws {
        try setUpDevice()
        try run(at: "2026-11-01T18:00:00Z")
        // 45 days later: the first run closes the oldest 31.
        try run(at: "2026-12-16T18:00:00Z")
        XCTAssertNotNil(try record("2026-12-01").close)
        XCTAssertNil(try record("2026-12-02").close)
        try run(at: "2026-12-16T18:01:00Z")
        XCTAssertNotNil(try record("2026-12-15").close)
        XCTAssertNil(try record("2026-12-16").close)
    }

    func testADayFromANewerVersionIsSkippedAndTheRestClosed() throws {
        try setUpDevice()
        try run(at: "2026-12-15T18:00:00Z")
        try Data(#"{"format":99,"value":{}}"#.utf8).write(to: fileURL(.day(Counting.day("2026-12-16"))))
        try run(at: "2026-12-18T18:00:00Z")
        XCTAssertNotNil(try record("2026-12-15").close)
        XCTAssertNotNil(try record("2026-12-17").close)
        XCTAssertThrowsError(try record("2026-12-16"))
    }

    func testUnreadableSettingsUnlock() throws {
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(shield.lastLocked, true)
        try Data(#"{"format":99,"value":{}}"#.utf8).write(to: fileURL(.settings))
        XCTAssertThrowsError(try run(at: "2026-12-16T18:05:00Z"))
        XCTAssertEqual(shield.lastLocked, false)
        XCTAssertNil(shield.applied.last?.picks)
    }

    func testATimeZoneChangeThatMovesNowIntoTheNextDay() throws {
        try setUpDevice()
        try add(Lock.record("2026-12-16", commits: 2, at: "2026-12-16T15:00:00Z"))
        // 3:00 AM in Chicago: still the 16th, goal met.
        XCTAssertEqual(try run(at: "2026-12-17T09:00:00Z").reason, .goalMet)
        // Flown to New York: 4:00 AM, the 17th. The 16th closes and apps lock.
        let outcome = try run(at: "2026-12-17T09:00:00Z", timeZone: Counting.zone("America/New_York"))
        XCTAssertEqual(outcome.reason, .goalNotMet)
        XCTAssertEqual(shield.lastLocked, true)
        XCTAssertEqual(try record("2026-12-16").close?.met, true)
    }

    func testDaysToCloseIsCapped() throws {
        let today = try Counting.day("2026-12-16")
        let days = DayCloser.daysToClose(today: today, lastClosed: nil, firstDay: try Counting.day("2020-01-01"),
                                         startFresh: nil)
        XCTAssertEqual(days.count, DayCloser.maxPerRun)
        XCTAssertEqual(days.first, today.adding(days: -DayCloser.maxDays))
        XCTAssertEqual(DayCloser.daysToClose(today: today, lastClosed: today, firstDay: nil, startFresh: nil), [])
        XCTAssertEqual(DayCloser.daysToClose(today: today, lastClosed: nil, firstDay: nil, startFresh: nil), [])
    }

    // MARK: The day-end schedule

    func testRegistersTheScheduleOnce() throws {
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        try run(at: "2026-12-16T18:05:00Z", .dayEnd)
        XCTAssertEqual(scheduler.registrations, [.fourAM])
    }

    func testChangingTheDayEndRegistersItAgain() throws {
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        let five = try XCTUnwrap(DayEnd(minutesAfterMidnight: 5 * 60))
        try store.update(.settings) { $0.dayEnd = Counting.stamped(five) }
        try run(at: "2026-12-16T18:05:00Z", .settingsChanged)
        XCTAssertEqual(scheduler.registrations, [.fourAM, five])
    }

    func testChangingTheTimeZoneRegistersItAgain() throws {
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        try run(at: "2026-12-16T18:05:00Z", timeZone: Counting.zone("America/New_York"))
        XCTAssertEqual(scheduler.registrations, [.fourAM, .fourAM])
    }

    func testAScheduleTheSystemLostIsRegisteredAgain() throws {
        try setUpDevice()
        try run(at: "2026-12-16T18:00:00Z")
        scheduler.registered = false
        // Only the app opening and the day ending ask the system.
        try run(at: "2026-12-16T18:05:00Z", .push)
        XCTAssertEqual(scheduler.registrations.count, 1)
        try run(at: "2026-12-16T18:06:00Z", .appOpen)
        XCTAssertEqual(scheduler.registrations.count, 2)
    }

    func testAFailedRegistrationStillDecidesAndIsTriedAgain() throws {
        try setUpDevice()
        scheduler.fails = true
        XCTAssertEqual(try run(at: "2026-12-16T18:00:00Z").reason, .goalNotMet)
        XCTAssertEqual(shield.lastLocked, true)
        scheduler.fails = false
        try run(at: "2026-12-16T18:05:00Z")
        XCTAssertEqual(scheduler.registrations, [.fourAM])
    }
}
