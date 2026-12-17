// SettingsLockCheckTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What a settings change does to the lock now, so a page can warn before
/// it locks apps again.
final class SettingsLockCheckTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .current

    private func load(_ fixture: Fixture) -> (AppSnapshot, Date) {
        let now = Fixture.now(in: zone)
        return (fixture.snapshot(now: now, timeZone: zone), now)
    }

    private func locksAgain(_ fixture: Fixture, at time: Date? = nil,
                            change: (inout UserSettings) -> Void) -> Bool {
        let (snapshot, now) = load(fixture)
        var changed = snapshot.settings
        change(&changed)
        return SettingsLockCheck.locksAgain(from: snapshot.settings, to: changed, snapshot: snapshot,
                                            now: time ?? now, timeZone: zone)
    }

    func testRaisingAMetGoalPastTodaysCountLocksAgain() {
        XCTAssertTrue(locksAgain(.goalMet) { $0.goal.value = 6 })
        XCTAssertFalse(locksAgain(.goalMet) { $0.goal.value = 5 }, "Still met")
        XCTAssertFalse(locksAgain(.goalMet) { $0.goal.value = 4 })
    }

    func testAChangeWhileLockedDoesntWarn() {
        XCTAssertFalse(locksAgain(.threeOfFive) { $0.goal.value = 8 }, "Already locked")
        XCTAssertFalse(locksAgain(.threeOfFive) { $0.goal.value = 3 }, "Unlocks")
    }

    func testTurningTodayBackOnLocksAgain() {
        // Thursday is a day off in this fixture, with nothing shipped.
        XCTAssertTrue(locksAgain(.dayOff) { settings in
            settings.countingDays.value = CountingDays.weekdays
        })
    }

    func testTurningTodayOffUnlocksWithoutWarning() {
        let (snapshot, now) = load(.threeOfFive)
        var changed = snapshot.settings
        changed.countingDays.value = CountingDays([.monday, .tuesday, .wednesday, .friday]) ?? .weekdays
        XCTAssertFalse(SettingsLockCheck.locksAgain(from: snapshot.settings, to: changed, snapshot: snapshot,
                                                    now: now, timeZone: zone))
        let outcome = SettingsLockCheck.outcome(changed, snapshot: snapshot, now: now, timeZone: zone)
        XCTAssertEqual(outcome?.reason, .dayOff)
        XCTAssertEqual(outcome?.isLocked, false)
    }

    /// At 2:00 AM on Friday, a 4:00 AM day end still makes it Thursday,
    /// whose goal was met. Moving the day end to 1:00 AM makes it Friday,
    /// with nothing shipped, as `DayBoundary` says: apps lock again.
    func testMovingTheDayEndMovesTodayAsDayBoundarySays() throws {
        let (snapshot, _) = load(.goalMet)
        let friday2AM = FixtureCalendar(timeZone: zone).date(daysBeforeToday: -1, hour: 2)
        var changed = snapshot.settings
        changed.dayEnd.value = try XCTUnwrap(DayEnd(minutesAfterMidnight: 60))

        let before = try XCTUnwrap(SettingsLockCheck.today(snapshot.settings, now: friday2AM, timeZone: zone))
        let after = try XCTUnwrap(SettingsLockCheck.today(changed, now: friday2AM, timeZone: zone))
        XCTAssertEqual(before.day, DayKey(year: 2026, month: 12, day: 17))
        XCTAssertEqual(after.day, DayKey(year: 2026, month: 12, day: 18))
        XCTAssertEqual(after, try DayBoundary.day(containing: friday2AM, dayEnd: changed.dayEnd.value, timeZone: zone))

        XCTAssertTrue(SettingsLockCheck.locksAgain(from: snapshot.settings, to: changed, snapshot: snapshot,
                                                   now: friday2AM, timeZone: zone))
        // A later day end keeps it Thursday.
        var later = snapshot.settings
        later.dayEnd.value = try XCTUnwrap(DayEnd(minutesAfterMidnight: 5 * 60))
        XCTAssertFalse(SettingsLockCheck.locksAgain(from: snapshot.settings, to: later, snapshot: snapshot,
                                                    now: friday2AM, timeZone: zone))
    }

    /// On a restored phone the picks can't be read, so nothing locks; new
    /// picks that can be read lock at once while the goal isn't met.
    func testNewPicksOnARestoredPhoneLockAgain() throws {
        let (snapshot, now) = load(.appsUnreadable)
        let picks = try XCTUnwrap(snapshot.device?.appSelection)
        XCTAssertTrue(SettingsLockCheck.locksAgain(picks: picks, snapshot: snapshot, now: now, timeZone: zone))
    }

    func testNewPicksWhileLockedDontWarn() throws {
        let (snapshot, now) = load(.threeOfFive)
        let picks = try XCTUnwrap(snapshot.device?.appSelection)
        XCTAssertFalse(SettingsLockCheck.locksAgain(picks: picks, snapshot: snapshot, now: now, timeZone: zone))
    }

    func testNothingToDecideWithoutADevice() {
        let (loaded, now) = load(.goalMet)
        var snapshot = loaded
        snapshot.device = nil
        var changed = snapshot.settings
        changed.goal.value = 9
        XCTAssertFalse(SettingsLockCheck.locksAgain(from: snapshot.settings, to: changed, snapshot: snapshot,
                                                    now: now, timeZone: zone))
    }
}
