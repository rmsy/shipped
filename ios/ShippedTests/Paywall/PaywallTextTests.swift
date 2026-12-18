// PaywallTextTests.swift
import XCTest
@testable import Shipped

/// What the paywall says about each plan, from the store's price and
/// periods (in English, the development language).
final class PaywallTextTests: XCTestCase {
    private let yearly = PlanOffer(plan: .yearly, price: "$29.99", period: PlanPeriod(value: 1, unit: .year),
                                   trial: PlanPeriod(value: 1, unit: .week))
    private let monthly = PlanOffer(plan: .monthly, price: "$4.99", period: PlanPeriod(value: 1, unit: .month), trial: nil)

    func testTheYearlyTrial() {
        XCTAssertEqual(PaywallText.headline(yearly), "7 days free, then $29.99 a year.")
        XCTAssertEqual(PaywallText.detail(yearly), "Nothing to pay today. We’ll remind you 2 days before your trial ends.")
        XCTAssertEqual(PaywallText.subscribe(yearly), "Start my free week")
        XCTAssertEqual(PaywallText.billed(yearly), "$29.99 a year")
        XCTAssertEqual(PaywallText.trialLength(PlanPeriod(value: 7, unit: .day)), "7 days free")
        XCTAssertEqual(PaywallText.reminderBody(yearly), "Your free trial ends in 2 days. Then it’s $29.99 a year.")
    }

    func testTheReminderWhenThePriceIsntKnown() {
        XCTAssertEqual(PaywallText.reminderBody(nil), "Your free trial ends in 2 days.")
    }

    func testMonthly() {
        XCTAssertEqual(PaywallText.headline(monthly), "$4.99 a month.")
        XCTAssertEqual(PaywallText.detail(monthly), "Renews every month.")
        XCTAssertEqual(PaywallText.subscribe(monthly), "Subscribe")
        XCTAssertEqual(PaywallText.name(.monthly), "Monthly")
    }

    func testYearlyForSomeoneWhoHadTheTrial() {
        let noTrial = PlanOffer(plan: .yearly, price: "$29.99", period: yearly.period, trial: nil)
        XCTAssertEqual(PaywallText.headline(noTrial), "$29.99 a year.")
        XCTAssertEqual(PaywallText.detail(noTrial), "Renews every year.")
        XCTAssertEqual(PaywallText.subscribe(noTrial), "Subscribe")
    }

    func testOtherLengths() {
        XCTAssertEqual(PaywallText.trialLength(PlanPeriod(value: 1, unit: .month)), "1 month free")
        XCTAssertEqual(PaywallText.trialLength(PlanPeriod(value: 3, unit: .day)), "3 days free")
        XCTAssertEqual(PaywallText.subscribe(PlanOffer(plan: .yearly, price: "$29.99", period: yearly.period,
                                                       trial: PlanPeriod(value: 2, unit: .week))),
                       "Start my free trial")
        let quarterly = PlanOffer(plan: .monthly, price: "$12.99", period: PlanPeriod(value: 3, unit: .month), trial: nil)
        XCTAssertEqual(PaywallText.billed(quarterly), "$12.99 every 3 months")
        XCTAssertEqual(PaywallText.detail(quarterly), "Renews every 3 months.")
    }

    func testPeriodsInDaysAndTheirEnds() throws {
        XCTAssertEqual(PlanPeriod(value: 1, unit: .week).days, 7)
        XCTAssertNil(PlanPeriod(value: 1, unit: .month).days)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let start = Date(timeIntervalSince1970: 1_797_350_531)
        XCTAssertEqual(PlanPeriod(value: 1, unit: .week).end(from: start, calendar: calendar),
                       start.addingTimeInterval(7 * 86_400))
    }

    func testTheReminderComesTwoDaysBeforeTheTrialEnds() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let now = Date(timeIntervalSince1970: 1_797_350_531)
        let ends = now.addingTimeInterval(7 * 86_400)
        XCTAssertEqual(TrialReminder.date(trialEndsAt: ends, now: now, calendar: calendar),
                       ends.addingTimeInterval(-2 * 86_400))
        // A sandbox trial of minutes has no time for it.
        XCTAssertNil(TrialReminder.date(trialEndsAt: now.addingTimeInterval(180), now: now, calendar: calendar))
    }
}
