// SubscriptionStanding.swift
import Foundation
import SharedKit

/// How the subscription stands for the screens here (#124): what the
/// Subscription page says, whether Today shows the payment card, and
/// whether the app opens on "Subscription ended". Pure: the clock is passed
/// in.
///
/// Ended follows the lock's own rule (`SubscriptionLapse`), never the
/// status alone: a grace period whose end has passed has ended too, and
/// billing retry after the grace period counts as ended (Isaac, December
/// 17, 2026), while a trial or an active subscription read before a renewal
/// the app hasn't seen yet still works. Offline, the store keeps the last
/// state read, so an entitlement that can't be refreshed is never ended
/// before its known end date.
enum SubscriptionStanding: Equatable, Sendable {
    /// Nothing read from the App Store yet.
    case unknown
    /// A free trial, ending at `endsAt` when the store says.
    case trial(endsAt: Date?)
    /// Paid up to `paidThrough`. Whether it renews then isn't in the
    /// contract, so nothing here says it will.
    case active(paidThrough: Date?)
    /// Access that never ends, as TestFlight testers get: an active
    /// subscription with no end date.
    case lifetime
    /// A renewal failed and Apple's billing grace period keeps Shipped
    /// working, until `accessEndsAt` when the store says.
    case paymentProblem(accessEndsAt: Date?)
    /// Ended: expired, billing retry after the grace period, a grace period
    /// that ran out, or never subscribed. `stillRetrying` while Apple still
    /// tries to collect the payment (billing retry), which updating the
    /// payment details can settle without a new purchase.
    case ended(at: Date, stillRetrying: Bool)

    init(_ state: SubscriptionState?, now: Date) {
        guard let state else {
            self = .unknown
            return
        }
        let stillRetrying = state.status == .billingRetry
        if let endedAt = SubscriptionLapse.endedAt(state, now: now) {
            self = .ended(at: endedAt, stillRetrying: stillRetrying)
            return
        }
        switch state.status {
        case .trial:
            self = .trial(endsAt: state.expiresAt)
        case .active:
            self = state.expiresAt.map { .active(paidThrough: $0) } ?? .lifetime
        case .gracePeriod:
            self = .paymentProblem(accessEndsAt: state.gracePeriodEndsAt ?? state.expiresAt)
        case .billingRetry, .expired, .none:
            // `SubscriptionLapse` ends these. Kept here so a change to its
            // rule fails safe: shown as ended, as the lock would unlock.
            self = .ended(at: now, stillRetrying: stillRetrying)
        }
    }

    var isEnded: Bool {
        if case .ended = self { return true }
        return false
    }

    /// Whether the user is subscribed through the App Store, so Apple's
    /// Manage Subscriptions sheet has something to show.
    var hasAppStoreSubscription: Bool {
        switch self {
        case .trial, .active, .paymentProblem: return true
        case .ended(_, let stillRetrying): return stillRetrying
        case .unknown, .lifetime: return false
        }
    }

    /// Whether Apple's payment details page can settle it: a payment
    /// problem, or billing retry after the grace period.
    var offersPaymentUpdate: Bool {
        switch self {
        case .paymentProblem: return true
        case .ended(_, let stillRetrying): return stillRetrying
        case .unknown, .trial, .active, .lifetime: return false
        }
    }
}

/// Apple's pages for the subscription.
enum SubscriptionLinks {
    /// The App Store's payment details, where a failed renewal is fixed
    /// (StoreKit's "Handling Subscriptions Billing").
    static let updatePayment = URL(string: "https://apps.apple.com/account/billing")!
    /// Apple's standard Terms of Use, as on the paywall, until Shipped has
    /// its own page (#42).
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Where #42 puts the privacy policy, as on the paywall. Production's site
    /// in every build: it is a public page, not a call to the Worker.
    static let privacy = BackendEnvironment.production.workerURL.appendingPathComponent("privacy")
}
