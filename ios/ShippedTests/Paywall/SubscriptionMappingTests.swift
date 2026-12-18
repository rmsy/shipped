// SubscriptionMappingTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The contract's state from RevenueCat's entitlement and from StoreKit's
/// statuses.
final class SubscriptionMappingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_350_531)
    private var later: Date { now.addingTimeInterval(7 * 86_400) }
    private var earlier: Date { now.addingTimeInterval(-3 * 86_400) }

    // MARK: RevenueCat

    func testNoEntitlementWasNeverSubscribed() {
        XCTAssertEqual(SubscriptionMapping.state(nil as EntitlementFacts?, checkedAt: now),
                       SubscriptionState(status: .none, checkedAt: now))
    }

    func testAnActiveTrialAndAnActiveSubscription() {
        let trial = EntitlementFacts(isActive: true, isTrial: true, expiresAt: later)
        XCTAssertEqual(SubscriptionMapping.state(trial, checkedAt: now),
                       SubscriptionState(status: .trial, expiresAt: later, checkedAt: now))
        let paid = EntitlementFacts(isActive: true, isTrial: false, expiresAt: later)
        XCTAssertEqual(SubscriptionMapping.state(paid, checkedAt: now),
                       SubscriptionState(status: .active, expiresAt: later, checkedAt: now))
    }

    func testLifetimeAccessIsActiveWithoutAnEnd() {
        let lifetime = EntitlementFacts(isActive: true, isTrial: false, expiresAt: nil)
        let state = SubscriptionMapping.state(lifetime, checkedAt: now)
        XCTAssertEqual(state, SubscriptionState(status: .active, checkedAt: now))
        XCTAssertTrue(state.works(at: now.addingTimeInterval(1e9)))
    }

    func testABillingIssueIsTheGracePeriodThenBillingRetry() {
        let grace = EntitlementFacts(isActive: true, isTrial: false, expiresAt: later, billingIssueDetectedAt: earlier)
        XCTAssertEqual(SubscriptionMapping.state(grace, checkedAt: now),
                       SubscriptionState(status: .gracePeriod, expiresAt: later, gracePeriodEndsAt: later, checkedAt: now))
        let retry = EntitlementFacts(isActive: false, isTrial: false, expiresAt: earlier, billingIssueDetectedAt: earlier)
        let state = SubscriptionMapping.state(retry, checkedAt: now)
        XCTAssertEqual(state, SubscriptionState(status: .billingRetry, expiresAt: earlier,
                                                gracePeriodEndsAt: earlier, checkedAt: now))
        XCTAssertFalse(state.works(at: now))
    }

    func testAnInactiveEntitlementHasExpired() {
        let ended = EntitlementFacts(isActive: false, isTrial: false, expiresAt: earlier)
        XCTAssertEqual(SubscriptionMapping.state(ended, checkedAt: now),
                       SubscriptionState(status: .expired, expiresAt: earlier, checkedAt: now))
        // A billing issue after the user cancelled is not retried.
        let cancelled = EntitlementFacts(isActive: false, isTrial: false, expiresAt: earlier,
                                         billingIssueDetectedAt: earlier, unsubscribeDetectedAt: earlier)
        XCTAssertEqual(SubscriptionMapping.state(cancelled, checkedAt: now).status, .expired)
    }

    // MARK: StoreKit

    func testNoStatusesWasNeverSubscribed() {
        XCTAssertEqual(SubscriptionMapping.state([RenewalFacts](), checkedAt: now),
                       SubscriptionState(status: .none, checkedAt: now))
    }

    func testEachStanding() {
        func state(_ standing: RenewalFacts.Standing, trial: Bool = false) -> SubscriptionState {
            SubscriptionMapping.state([RenewalFacts(standing: standing, expiresAt: later,
                                                    gracePeriodEndsAt: standing == .gracePeriod ? later : nil,
                                                    isFreeTrial: trial)], checkedAt: now)
        }
        XCTAssertEqual(state(.subscribed, trial: true).status, .trial)
        XCTAssertEqual(state(.subscribed).status, .active)
        XCTAssertEqual(state(.gracePeriod), SubscriptionState(status: .gracePeriod, expiresAt: later,
                                                              gracePeriodEndsAt: later, checkedAt: now))
        XCTAssertEqual(state(.billingRetry).status, .billingRetry)
        XCTAssertEqual(state(.billingRetry).gracePeriodEndsAt, later, "Without a grace period, it ended at expiry")
        XCTAssertEqual(state(.expired).status, .expired)
        XCTAssertEqual(state(.revoked).status, .expired)
    }

    func testTheBestStandingWinsThenTheLatestExpiry() {
        let expired = RenewalFacts(standing: .expired, expiresAt: later, gracePeriodEndsAt: nil, isFreeTrial: false)
        let active = RenewalFacts(standing: .subscribed, expiresAt: earlier, gracePeriodEndsAt: nil, isFreeTrial: false)
        XCTAssertEqual(SubscriptionMapping.state([expired, active], checkedAt: now).status, .active)
        let older = RenewalFacts(standing: .subscribed, expiresAt: now, gracePeriodEndsAt: nil, isFreeTrial: true)
        let newer = RenewalFacts(standing: .subscribed, expiresAt: later, gracePeriodEndsAt: nil, isFreeTrial: false)
        XCTAssertEqual(SubscriptionMapping.state([newer, older], checkedAt: now),
                       SubscriptionState(status: .active, expiresAt: later, checkedAt: now))
    }

    // MARK: The plan

    private let yearly = "me.isaacmoore.shipped.yearly"
    private let monthly = "me.isaacmoore.shipped.monthly"

    func testAnEntitlementsPlanIsItsProducts() {
        let trial = EntitlementFacts(isActive: true, isTrial: true, expiresAt: later, productID: yearly)
        XCTAssertEqual(SubscriptionMapping.plan(trial), .yearly)
        let paid = EntitlementFacts(isActive: true, isTrial: false, expiresAt: later, productID: monthly)
        XCTAssertEqual(SubscriptionMapping.plan(paid), .monthly)
        // Whatever its state: the screen decides what to show.
        let ended = EntitlementFacts(isActive: false, isTrial: false, expiresAt: earlier, productID: monthly)
        XCTAssertEqual(SubscriptionMapping.plan(ended), .monthly)
    }

    func testLifetimeAccessIsActiveForeverWithoutAPlan() {
        let promotional = EntitlementFacts(isActive: true, isTrial: false, expiresAt: nil,
                                           productID: "rc_promo_shipped_lifetime")
        XCTAssertEqual(SubscriptionMapping.plan(promotional), .lifetime)
        XCTAssertEqual(SubscriptionMapping.plan(EntitlementFacts(isActive: true, isTrial: false, expiresAt: nil)),
                       .lifetime)
        // A plan's product with no end is still that plan.
        let open = EntitlementFacts(isActive: true, isTrial: false, expiresAt: nil, productID: yearly)
        XCTAssertEqual(SubscriptionMapping.plan(open), .yearly)
    }

    func testNoPlanWithoutAnEntitlementOrAPlansProduct() {
        XCTAssertNil(SubscriptionMapping.plan(nil as EntitlementFacts?))
        // A grant that ends isn't lifetime access.
        let weekLong = EntitlementFacts(isActive: true, isTrial: false, expiresAt: later,
                                        productID: "rc_promo_shipped_weekly")
        XCTAssertNil(SubscriptionMapping.plan(weekLong))
        let endedGrant = EntitlementFacts(isActive: false, isTrial: false, expiresAt: nil,
                                          productID: "rc_promo_shipped_lifetime")
        XCTAssertNil(SubscriptionMapping.plan(endedGrant))
    }

    func testTheBestSubscriptionsPlan() {
        XCTAssertNil(SubscriptionMapping.plan([RenewalFacts]()))
        let expired = RenewalFacts(standing: .expired, expiresAt: later, gracePeriodEndsAt: nil, isFreeTrial: false,
                                   productID: monthly)
        let active = RenewalFacts(standing: .subscribed, expiresAt: earlier, gracePeriodEndsAt: nil, isFreeTrial: false,
                                  productID: yearly)
        XCTAssertEqual(SubscriptionMapping.plan([expired, active]), .yearly)
        XCTAssertEqual(SubscriptionMapping.plan([expired]), .monthly)
        let trial = RenewalFacts(standing: .subscribed, expiresAt: later, gracePeriodEndsAt: nil, isFreeTrial: true,
                                 productID: yearly)
        XCTAssertEqual(SubscriptionMapping.plan([trial]), .yearly)
        let unknown = RenewalFacts(standing: .subscribed, expiresAt: later, gracePeriodEndsAt: nil, isFreeTrial: false,
                                   productID: "me.isaacmoore.shipped.weekly")
        XCTAssertNil(SubscriptionMapping.plan([unknown]))
    }

    // MARK: Standing

    func testTheSameStandingIgnoresWhenItWasRead() {
        let first = SubscriptionState(status: .trial, expiresAt: later, checkedAt: now)
        XCTAssertTrue(first.hasSameStanding(as: SubscriptionState(status: .trial, expiresAt: later, checkedAt: later)))
        XCTAssertFalse(first.hasSameStanding(as: SubscriptionState(status: .active, expiresAt: later, checkedAt: now)))
        XCTAssertFalse(first.hasSameStanding(as: SubscriptionState(status: .trial, expiresAt: now, checkedAt: now)))
    }

    func testWhatWorks() {
        XCTAssertTrue(SubscriptionState(status: .trial, expiresAt: earlier, checkedAt: now).works(at: now))
        XCTAssertTrue(SubscriptionState(status: .gracePeriod, gracePeriodEndsAt: later, checkedAt: now).works(at: now))
        XCTAssertFalse(SubscriptionState(status: .gracePeriod, gracePeriodEndsAt: earlier, checkedAt: now).works(at: now))
        XCTAssertFalse(SubscriptionState(status: .none, checkedAt: now).works(at: now))
        XCTAssertFalse(SubscriptionState(status: .expired, expiresAt: earlier, checkedAt: now).works(at: now))
    }

    func testPlansByProductID() {
        XCTAssertEqual(Plan(productID: "me.isaacmoore.shipped.yearly"), .yearly)
        XCTAssertEqual(Plan(productID: "me.isaacmoore.shipped.monthly"), .monthly)
        XCTAssertNil(Plan(productID: "me.isaacmoore.shipped.lifetime"))
        XCTAssertEqual(Plan.allCases.map(\.productID), ["me.isaacmoore.shipped.yearly", "me.isaacmoore.shipped.monthly"])
    }
}
