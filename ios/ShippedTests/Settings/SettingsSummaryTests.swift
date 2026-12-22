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

    func testThePassValues() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(SettingsSummary.pass(.available), .oneLeft)
        let use = PassUse(week: DayKey(year: 2000, month: 12, day: 25)!, startedAt: now,
                          endsAt: now.addingTimeInterval(PassRules.duration))
        XCTAssertEqual(SettingsSummary.pass(.running(use)), .running)
        XCTAssertEqual(SettingsSummary.pass(.used(use, nextAt: now)), .noneLeft)
        XCTAssertNil(SettingsSummary.pass(nil))
    }

    /// Each standing's row value, with and without a plan (#345).
    func testTheRowReadsEachStanding() {
        let day = Date(timeIntervalSinceReferenceDate: 86_400)
        func row(_ standing: SubscriptionStanding, _ plan: CurrentPlan? = nil) -> SettingsSummary.Subscription? {
            SettingsSummary.subscription(standing, plan: plan)
        }
        // Before the App Store answers: the row's title alone.
        XCTAssertNil(row(.unknown, .yearly))
        // A trial or a subscription with an end date shows its plan once
        // known. A lifetime plan there isn't lifetime access: the page
        // shows no plan either.
        let running: [(SubscriptionStanding, SettingsSummary.Subscription)] = [
            (.trial(endsAt: day), .trial), (.active(paidThrough: day), .active),
        ]
        for (standing, unnamed) in running {
            XCTAssertEqual(row(standing, .yearly), .plan(.yearly), "\(standing)")
            XCTAssertEqual(row(standing, .monthly), .plan(.monthly), "\(standing)")
            XCTAssertEqual(row(standing), unnamed, "\(standing)")
            XCTAssertEqual(row(standing, .lifetime), unnamed, "\(standing)")
        }
        // Lifetime access reads as such, and a payment problem and an end
        // say so, whatever the plan.
        for plan in [nil, CurrentPlan.lifetime, .yearly, .monthly] {
            let name = String(describing: plan)
            XCTAssertEqual(row(.lifetime, plan), .plan(.lifetime), name)
            XCTAssertEqual(row(.paymentProblem(accessEndsAt: day), plan), .paymentProblem, name)
            XCTAssertEqual(row(.ended(at: day, stillRetrying: true), plan), .ended, name)
        }
    }

    /// From the stored state, the row reads the page's standing: what
    /// `SubscriptionTests` checks of the standing holds for the row.
    func testTheRowFollowsTheStoredState() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        func row(_ status: SubscriptionState.Status, expires: Date? = nil) -> SettingsSummary.Subscription? {
            SettingsSummary.subscription(SubscriptionState(status: status, expiresAt: expires, checkedAt: now),
                                         plan: .yearly, now: now)
        }
        XCTAssertNil(SettingsSummary.subscription(nil, plan: .yearly, now: now))
        XCTAssertEqual(row(.active, expires: now.addingTimeInterval(3600)), .plan(.yearly))
        // Active with no end date is lifetime access, as on the page.
        XCTAssertEqual(row(.active), .plan(.lifetime))
        // Billing retry and never subscribed have ended, as the page and
        // the app say.
        XCTAssertEqual(row(.billingRetry), .ended)
        XCTAssertEqual(row(.none), .ended)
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
