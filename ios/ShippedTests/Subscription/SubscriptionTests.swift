// SubscriptionTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// How the subscription stands for the Subscription page, the payment card
/// and "Subscription ended" (#124): the lock's rule decides ended.
final class SubscriptionStandingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)
    private var past: Date { now.addingTimeInterval(-86_400) }
    private var later: Date { now.addingTimeInterval(86_400) }

    private func standing(_ status: SubscriptionState.Status, expires: Date? = nil,
                          graceEnds: Date? = nil) -> SubscriptionStanding {
        SubscriptionStanding(SubscriptionState(status: status, expiresAt: expires, gracePeriodEndsAt: graceEnds,
                                               checkedAt: past), now: now)
    }

    func testNothingReadYetIsUnknownAndNotEnded() {
        let standing = SubscriptionStanding(nil, now: now)
        XCTAssertEqual(standing, .unknown)
        XCTAssertFalse(standing.isEnded)
    }

    func testATrialOrActiveSubscriptionWorksEvenPastItsDate() {
        XCTAssertEqual(standing(.trial, expires: later), .trial(endsAt: later))
        XCTAssertEqual(standing(.active, expires: later), .active(paidThrough: later))
        // A renewal the app hasn't read yet must not end it.
        XCTAssertEqual(standing(.active, expires: past), .active(paidThrough: past))
        XCTAssertEqual(standing(.trial, expires: past), .trial(endsAt: past))
    }

    func testAnActiveSubscriptionWithNoEndIsLifetimeAccess() {
        let lifetime = standing(.active)
        XCTAssertEqual(lifetime, .lifetime)
        XCTAssertFalse(lifetime.isEnded)
        XCTAssertFalse(lifetime.hasAppStoreSubscription, "Nothing to manage")
    }

    func testTheGracePeriodIsAPaymentProblemThatStillWorks() {
        let problem = standing(.gracePeriod, expires: later, graceEnds: later)
        XCTAssertEqual(problem, .paymentProblem(accessEndsAt: later))
        XCTAssertFalse(problem.isEnded)
        XCTAssertTrue(problem.offersPaymentUpdate)
        XCTAssertTrue(problem.hasAppStoreSubscription)
        XCTAssertEqual(standing(.gracePeriod), .paymentProblem(accessEndsAt: nil), "Apple gave no date")
    }

    func testAGracePeriodThatRanOutHasEnded() {
        XCTAssertEqual(standing(.gracePeriod, expires: past, graceEnds: past), .ended(at: past, stillRetrying: false))
    }

    func testBillingRetryAfterTheGracePeriodHasEndedAndOffersThePaymentDetails() {
        // Isaac, December 17, 2026: billing retry counts as ended.
        let retrying = standing(.billingRetry, expires: past, graceEnds: past)
        XCTAssertEqual(retrying, .ended(at: past, stillRetrying: true))
        XCTAssertTrue(retrying.isEnded)
        XCTAssertTrue(retrying.offersPaymentUpdate)
    }

    func testExpiredAndNeverSubscribedHaveEnded() {
        let expired = standing(.expired, expires: past)
        XCTAssertEqual(expired, .ended(at: past, stillRetrying: false))
        XCTAssertFalse(expired.offersPaymentUpdate)
        XCTAssertFalse(expired.hasAppStoreSubscription)
        XCTAssertEqual(standing(SubscriptionState.Status.none), .ended(at: .distantPast, stillRetrying: false))
    }

    func testEndedFollowsTheLocksRule() {
        for status in SubscriptionState.Status.allCases {
            for (expires, graceEnds) in [(past, past), (later, later), (nil, nil)] {
                let state = SubscriptionState(status: status, expiresAt: expires, gracePeriodEndsAt: graceEnds,
                                              checkedAt: past)
                XCTAssertEqual(SubscriptionStanding(state, now: now).isEnded,
                               SubscriptionLapse.hasEnded(state, at: now), "\(status)")
            }
        }
    }
}

final class SubscriptionTextTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .current
    private let english = Locale(identifier: "en_US")

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9)))
    }

    func testADayThisYearLeavesTheYearOut() throws {
        let text = SubscriptionText(timeZone: zone, now: try date(2026, 12, 17), locale: english)
        XCTAssertEqual(text.day(try date(2026, 12, 26)), "December 26")
        XCTAssertEqual(text.day(try date(2027, 1, 2)), "January 2, 2027")
    }

    func testEachStandingHasItsDateRow() throws {
        let now = try date(2026, 12, 17)
        let text = SubscriptionText(timeZone: zone, now: now, locale: english)
        let end = try date(2026, 12, 26)
        XCTAssertEqual(text.dateRow(.paymentProblem(accessEndsAt: end))?.value, "December 26")
        XCTAssertNotNil(text.dateRow(.trial(endsAt: end)))
        XCTAssertNotNil(text.dateRow(.active(paidThrough: end)))
        XCTAssertNotNil(text.dateRow(.ended(at: end, stillRetrying: false)))
        XCTAssertNil(text.dateRow(.lifetime))
        XCTAssertNil(text.dateRow(.unknown))
        XCTAssertNil(text.dateRow(.paymentProblem(accessEndsAt: nil)))
        XCTAssertNil(text.dateRow(.ended(at: .distantPast, stillRetrying: false)), "Never subscribed")
    }

    func testTheEndedLineNamesTheStreakOnlyWhenThereIsOne() {
        XCTAssertTrue(SubscriptionText.endedDetail(streak: 13).contains("13"))
        XCTAssertEqual(SubscriptionText.endedDetail(streak: 0), SubscriptionText.endedDetail(streak: nil))
    }
}

/// Resubscribing says first when it locks the apps again.
final class SubscriptionEndedRulesTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .current

    private func locks(_ fixture: Fixture, change: (inout AppSnapshot) -> Void = { _ in }) -> Bool {
        let now = Fixture.now(in: zone)
        var snapshot = fixture.snapshot(now: now, timeZone: zone)
        change(&snapshot)
        return SubscriptionEndedRules.resubscribingLocks(snapshot, now: now, timeZone: zone)
    }

    func testACountingDayWithItsGoalNotMetLocksAgain() {
        // Thursday counts, and nothing shipped yet.
        XCTAssertTrue(locks(.subscriptionEnded))
        XCTAssertTrue(locks(.billingRetry))
    }

    func testAMetGoalOrADayOffDoesNot() {
        XCTAssertFalse(locks(.subscriptionEnded) { snapshot in
            snapshot.days = Fixture.goalMet.snapshot(now: Fixture.now(in: self.zone), timeZone: self.zone).days
        })
        XCTAssertFalse(locks(.subscriptionEnded) { snapshot in
            snapshot.settings.countingDays.value = CountingDays([.monday]) ?? .weekdays
        })
    }
}

/// The payment card on Today: shown once per payment problem.
@MainActor
final class PaymentProblemCardTests: XCTestCase {
    func testOfferedDuringAPaymentProblemOnly() {
        XCTAssertNotNil(PaymentProblemCard.offer(AppModel(source: FakeStore(.paymentProblem))))
        for fixture in [Fixture.threeOfFive, .lifetime, .billingRetry, .subscriptionEnded] {
            XCTAssertNil(PaymentProblemCard.offer(AppModel(source: FakeStore(fixture))), "\(fixture)")
        }
    }

    func testPutAwayItStaysAwayUntilAnotherPaymentProblem() throws {
        let store = FakeStore(.paymentProblem)
        let model = AppModel(source: store)
        guard case .paymentProblem(let end) = SubscriptionStanding(model.subscription, now: model.now) else {
            return XCTFail("Not a payment problem")
        }
        var markers = model.syncedMarkers
        markers.dismissedMessages[PaymentProblemCard.dismissalKey(accessEndsAt: end, timeZone: model.timeZone)] = model.now
        try model.save(.syncedMarkers(markers))
        XCTAssertNil(PaymentProblemCard.offer(model))

        // A later payment problem ends on another day.
        var changed = store.snapshot
        let next = try XCTUnwrap(end).addingTimeInterval(30 * 86_400)
        changed.subscription = SubscriptionState(status: .gracePeriod, expiresAt: next, gracePeriodEndsAt: next,
                                                 checkedAt: store.now)
        store.replace(changed)
        model.reload()
        XCTAssertNotNil(PaymentProblemCard.offer(model))
    }

    func testTheKeyIsTheDayTheGracePeriodEnds() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let end = Fixture.now(in: zone).addingTimeInterval(9 * 86_400)
        let key = PaymentProblemCard.dismissalKey(accessEndsAt: end, timeZone: zone)
        XCTAssertEqual(key, "subscription.paymentProblem.2026-12-26")
        // The same payment problem read again a little later keeps its key.
        XCTAssertEqual(PaymentProblemCard.dismissalKey(accessEndsAt: end.addingTimeInterval(60), timeZone: zone), key)
        XCTAssertEqual(PaymentProblemCard.dismissalKey(accessEndsAt: nil, timeZone: zone),
                       "subscription.paymentProblem.unknown")
    }

    func testTheCardTakesTodaysSlot() {
        let model = AppModel(source: FakeStore(.paymentProblem))
        let offers = TodayCardSources.all.compactMap { $0(model, RemoteFlags.fixed()) }
        XCTAssertEqual(TodayCardStack.top(of: offers)?.id, "subscription.paymentProblem")
    }
}

/// While lapsed, days neither add to the streak nor end it.
@MainActor
final class SubscriptionStreakTests: XCTestCase {
    func testALapsedWeekKeepsTheStreak() throws {
        let store = FakeStore(.billingRetry)
        let model = AppModel(source: store)
        let lapsed = store.snapshot.days.filter { $0.close?.kind == .lapsed }
        XCTAssertEqual(lapsed.count, 7)
        XCTAssertEqual(model.todayKind, .lapsed)
        // Every counting day before the lapse met its goal: they all count.
        let met = store.snapshot.days.filter { $0.close?.met == true }.count
        XCTAssertGreaterThan(met, 0)
        XCTAssertEqual(model.streak, met)
    }

    func testResubscribingOnAFixtureLeavesTheEndedScreen() {
        let store = FakeStore(.subscriptionEnded)
        let model = AppModel(source: store)
        XCTAssertTrue(SubscriptionStanding(model.subscription, now: model.now).isEnded)
        FixtureSubscription.record(SubscriptionState(status: .active, expiresAt: model.now.addingTimeInterval(86_400),
                                                     checkedAt: model.now), in: model)
        model.reload()
        XCTAssertFalse(SubscriptionStanding(model.subscription, now: model.now).isEnded)
    }
}
