// SettingsSummaryTests.swift
import FamilyControls
import XCTest
import SharedKit
@testable import Shipped

/// The values Settings shows beside its rows.
final class SettingsSummaryTests: XCTestCase {
    private let monday = 2
    private let sunday = 1

    func testTheWeekStartsOnTheLocalesFirstDay() {
        XCTAssertEqual(SettingsSummary.week(firstWeekday: monday).first, .monday)
        XCTAssertEqual(SettingsSummary.week(firstWeekday: sunday),
                       [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday])
        XCTAssertEqual(SettingsSummary.week(firstWeekday: 7).first, .saturday)
    }

    func testDaysInARowReadAsARange() {
        XCTAssertEqual(SettingsSummary.days(CountingDays.weekdays.days, firstWeekday: monday),
                       .run(first: .monday, last: .friday))
        XCTAssertEqual(SettingsSummary.days([.friday, .saturday, .sunday], firstWeekday: monday),
                       .run(first: .friday, last: .sunday))
        XCTAssertEqual(SettingsSummary.days([.sunday, .monday, .tuesday], firstWeekday: sunday),
                       .run(first: .sunday, last: .tuesday))
    }

    func testARunFollowsTheLocalesWeek() {
        // Saturday to Monday runs across a Sunday-first week's end.
        XCTAssertEqual(SettingsSummary.days([.saturday, .sunday, .monday], firstWeekday: sunday),
                       .list([.sunday, .monday, .saturday]))
        XCTAssertEqual(SettingsSummary.days([.saturday, .sunday, .monday], firstWeekday: 7),
                       .run(first: .saturday, last: .monday))
    }

    func testEveryDayAndOtherSets() {
        XCTAssertEqual(SettingsSummary.days(Set(Weekday.allCases), firstWeekday: monday), .everyDay)
        XCTAssertEqual(SettingsSummary.days([.friday, .monday, .wednesday], firstWeekday: monday),
                       .list([.monday, .wednesday, .friday]))
        XCTAssertEqual(SettingsSummary.days([.monday, .tuesday], firstWeekday: monday), .list([.monday, .tuesday]),
                       "Two days in a row read as a list")
        XCTAssertEqual(SettingsSummary.days([.thursday], firstWeekday: monday), .list([.thursday]))
    }

    func testNamesComeFromCalendarsSundayFirstArrays() {
        var english = Calendar(identifier: .gregorian)
        english.locale = Locale(identifier: "en_US")
        let symbols = english.standaloneWeekdaySymbols
        XCTAssertEqual(SettingsSummary.name(of: .monday, in: symbols), "Monday")
        XCTAssertEqual(SettingsSummary.name(of: .sunday, in: symbols), "Sunday")
        XCTAssertEqual(SettingsSummary.name(of: .saturday, in: symbols), "Saturday")
        XCTAssertEqual(SettingsSummary.name(of: .friday, in: english.shortStandaloneWeekdaySymbols), "Fri")
        XCTAssertEqual(SettingsSummary.name(of: .monday, in: []), "", "No symbols, no name")
    }

    func testPicksReadBackOrNot() throws {
        XCTAssertNil(SettingsSummary.picks(nil))
        XCTAssertNil(SettingsSummary.picks(Data("not picks".utf8)), "Unreadable picks show as none")
        let empty = try SettingsSummary.encodeSelection(FamilyActivitySelection())
        let picks = try XCTUnwrap(SettingsSummary.picks(empty))
        XCTAssertEqual(picks, SettingsSummary.Picks(apps: 0, categories: 0, websites: 0))
        XCTAssertTrue(picks.isEmpty)
    }

    func testWhatCountsCountsTheListedReposThatCount() {
        let catalog = RepoCatalog(repos: ["Mona/Site", "mona/notes", "acme/web", "acme/api"].map {
            RepoCatalog.Repo(fullName: $0, isPrivate: false)
        })
        var settings = UserSettings.initial
        XCTAssertEqual(SettingsSummary.repos(settings, catalog: catalog), .init(counting: 4, listed: 4))
        settings.repoSwitches["mona/site"] = Stamped(false, changedAt: .distantPast)
        XCTAssertEqual(SettingsSummary.repos(settings, catalog: catalog), .init(counting: 3, listed: 4),
                       "A switch matches a listed repo whatever its case")
        settings.ownerSwitches["acme"] = Stamped(false, changedAt: .distantPast)
        XCTAssertEqual(SettingsSummary.repos(settings, catalog: catalog), .init(counting: 1, listed: 4))
        settings.repoSwitches["acme/web"] = Stamped(true, changedAt: .distantPast)
        settings.repoSwitches["acme/api"] = Stamped(true, changedAt: .distantPast)
        settings.repoSwitches["mona/site"] = Stamped(nil, changedAt: .distantPast)
        XCTAssertEqual(SettingsSummary.repos(settings, catalog: catalog), .init(counting: 4, listed: 4),
                       "An org off with each of its repos switched back on: every repo counts")
        settings.repoSwitches["mona/gone"] = Stamped(false, changedAt: .distantPast)
        XCTAssertEqual(SettingsSummary.repos(settings, catalog: catalog), .init(counting: 4, listed: 4),
                       "A switch for a repo not on the list changes nothing")
    }

    func testWhatCountsShowsNothingBeforeTheListIsRead() {
        XCTAssertNil(SettingsSummary.repos(.initial, catalog: RepoCatalog()))
    }

    @MainActor
    func testTheTwoAccountsFixtureMatchesTheBoard() {
        let snapshot = FakeStore(.twoAccounts).snapshot
        XCTAssertEqual(SettingsSummary.repos(snapshot.settings, catalog: snapshot.repoCatalog),
                       .init(counting: 12, listed: 14))
    }

    func testTheRepoCountHasPluralForms() {
        XCTAssertEqual(String(localized: "\(12) of \(14) repos", table: "Settings"), "12 of 14 repos")
        XCTAssertEqual(String(localized: "\(1) of \(1) repos", table: "Settings"), "1 of 1 repo")
        XCTAssertEqual(String(localized: "\(0) of \(1) repos", table: "Settings"), "0 of 1 repo")
    }

    func testThePassAndSubscriptionValues() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(SettingsSummary.pass(.available), .oneLeft)
        let use = PassUse(week: DayKey(year: 2000, month: 12, day: 25)!, startedAt: now,
                          endsAt: now.addingTimeInterval(PassRules.duration))
        XCTAssertEqual(SettingsSummary.pass(.running(use)), .running)
        XCTAssertEqual(SettingsSummary.pass(.used(use, nextAt: now)), .noneLeft)
        XCTAssertNil(SettingsSummary.pass(nil))

        func status(
            _ status: SubscriptionState.Status, graceEnds: Date? = nil
        ) -> SettingsSummary.Subscription? {
            SettingsSummary.subscription(
                SubscriptionState(status: status, gracePeriodEndsAt: graceEnds, checkedAt: now), plan: nil, now: now)
        }
        XCTAssertEqual(status(.trial), .trial)
        XCTAssertEqual(status(.active), .active)
        // A failed renewal is a problem through the grace period, and ended
        // after it, as the lock decides (#124's ruling).
        XCTAssertEqual(status(.gracePeriod, graceEnds: now.addingTimeInterval(3600)), .paymentProblem)
        XCTAssertEqual(status(.gracePeriod, graceEnds: now.addingTimeInterval(-1)), .ended)
        XCTAssertEqual(status(.billingRetry), .ended)
        XCTAssertEqual(status(.expired), .ended)
        XCTAssertNil(status(.none))
        XCTAssertNil(SettingsSummary.subscription(nil, plan: nil, now: now))
    }

    func testThePlanShowsWhileTheSubscriptionWorks() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        func row(_ status: SubscriptionState.Status, _ plan: CurrentPlan?,
                 graceEnds: Date? = nil) -> SettingsSummary.Subscription? {
            SettingsSummary.subscription(
                SubscriptionState(status: status, gracePeriodEndsAt: graceEnds, checkedAt: now), plan: plan, now: now)
        }
        for plan in [CurrentPlan.yearly, .monthly, .lifetime] {
            XCTAssertEqual(row(.trial, plan), .plan(plan), "\(plan)")
            XCTAssertEqual(row(.active, plan), .plan(plan), "\(plan)")
            // A payment problem and an end say so over the plan.
            XCTAssertEqual(row(.gracePeriod, plan, graceEnds: now.addingTimeInterval(3600)), .paymentProblem, "\(plan)")
            XCTAssertEqual(row(.gracePeriod, plan, graceEnds: now.addingTimeInterval(-1)), .ended, "\(plan)")
            XCTAssertEqual(row(.billingRetry, plan), .ended, "\(plan)")
            XCTAssertEqual(row(.expired, plan), .ended, "\(plan)")
            XCTAssertNil(row(.none, plan), "\(plan)")
            XCTAssertNil(SettingsSummary.subscription(nil, plan: plan, now: now), "\(plan)")
        }
        // A plan not known yet: how it stands, as before.
        XCTAssertEqual(row(.trial, nil), .trial)
        XCTAssertEqual(row(.active, nil), .active)
    }

    func testTheDayEndIsATimeOnTodaysDate() throws {
        for identifier in ["America/Chicago", "Pacific/Auckland", "UTC"] {
            let zone = try XCTUnwrap(TimeZone(identifier: identifier))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let now = Fixture.now(in: zone)
            let halfPastOne = try XCTUnwrap(DayEnd(minutesAfterMidnight: 90))
            let time = SettingsSummary.time(of: halfPastOne, near: now, timeZone: zone)
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
            XCTAssertEqual(parts, DateComponents(year: 2026, month: 12, day: 17, hour: 1, minute: 30), identifier)
        }
    }

    /// Chicago skips 2:00 to 3:00 AM on March 14, 2027: a 2:30 day end
    /// is the jump, as Counting reads it.
    func testASkippedDayEndIsTheJump() throws {
        let chicago = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let noon = try XCTUnwrap(DayKey(year: 2027, month: 3, day: 14)).noon(in: chicago)
        let halfPastTwo = try XCTUnwrap(DayEnd(minutesAfterMidnight: 150))
        let time = SettingsSummary.time(of: halfPastTwo, near: noon, timeZone: chicago)
        XCTAssertEqual(time, Date(timeIntervalSince1970: 1_805_011_200)) // 2027-03-14T08:00:00Z
    }

    func testTheWheelOffersEveryHalfHourAndTheCurrentTime() {
        let options = DayEndOptions.all(including: 4 * 60)
        XCTAssertEqual(options.count, 48)
        XCTAssertEqual(options.first, 0)
        XCTAssertEqual(options.last, 23 * 60 + 30)
        let odd = DayEndOptions.all(including: 4 * 60 + 10)
        XCTAssertEqual(odd.count, 49)
        XCTAssertEqual(odd.firstIndex(of: 250), (odd.firstIndex(of: 240) ?? 0) + 1, "Kept in order")
    }
}
