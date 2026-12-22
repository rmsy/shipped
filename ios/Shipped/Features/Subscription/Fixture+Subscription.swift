// Fixture+Subscription.swift
// Debug builds only. This feature's fixtures, for any screen to use; `Fixture.allCases` gathers the list.
#if DEBUG
import Foundation
import SharedKit

extension Fixture {
    /// The subscription ended three days ago.
    static let subscriptionEnded = Fixture("subscriptionEnded") { $0.subscriptionEnded() }
    /// 3 of 5 today; a renewal payment failed, and Apple's billing grace
    /// period keeps Shipped working until December 26.
    static let paymentProblem = Fixture("paymentProblem") { $0.paymentProblem() }
    /// The grace period ran out a week ago and Apple still retries the
    /// payment: ended, with a lapsed week behind today.
    static let billingRetry = Fixture("billingRetry") { $0.billingRetry() }
    /// 3 of 5 today, with lifetime access (an active subscription with no
    /// end), as TestFlight testers have.
    static let lifetime = Fixture("lifetime") { $0.lifetime() }

    static let subscriptionFixtures: [Fixture] = [
        .subscriptionEnded, .paymentProblem, .billingRetry, .lifetime,
    ]
}

extension FixtureBuilder {
    func subscriptionEnded() -> AppSnapshot {
        var snapshot = setUp(today: 0, history: history(missed: [], lapsed: 1...3))
        snapshot.subscription = SubscriptionState(
            status: .expired,
            expiresAt: calendar.date(daysBeforeToday: 3, hour: 9),
            checkedAt: now
        )
        return snapshot
    }

    func paymentProblem() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]))
        let graceEnds = calendar.date(daysBeforeToday: -9, hour: 9)
        snapshot.subscription = SubscriptionState(
            status: .gracePeriod, expiresAt: graceEnds, gracePeriodEndsAt: graceEnds, checkedAt: now
        )
        return snapshot
    }

    func billingRetry() -> AppSnapshot {
        var snapshot = setUp(today: 0, history: history(missed: [], lapsed: 1...7))
        let graceEnded = calendar.date(daysBeforeToday: 7, hour: 9)
        snapshot.subscription = SubscriptionState(
            status: .billingRetry, expiresAt: graceEnded, gracePeriodEndsAt: graceEnded, checkedAt: now
        )
        return snapshot
    }

    func lifetime() -> AppSnapshot {
        var snapshot = setUp(today: 3, history: history(missed: [14]))
        snapshot.subscription = SubscriptionState(status: .active, expiresAt: nil, checkedAt: now)
        snapshot.plan = .lifetime
        return snapshot
    }
}
#endif
