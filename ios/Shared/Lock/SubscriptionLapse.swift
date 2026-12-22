// SubscriptionLapse.swift
import Foundation

/// Whether the subscription has ended, read from the state RevenueCat last
/// reported (#124), which the store keeps so the extensions can decide
/// without RevenueCat. Pure: the clock is passed in.
///
/// - A trial or an active subscription works, even past `expiresAt`: a
///   renewal the app hasn't read yet must not unlock anything.
/// - A failed renewal works through Apple's billing grace period, and has
///   ended once `gracePeriodEndsAt` passes.
/// - Billing retry (the grace period is over), expired, and never
///   subscribed have ended: nobody is locked out of their phone by an app
///   they aren't paying for.
/// - No state yet (`nil`) is not known to have ended.
public enum SubscriptionLapse {
    /// When the subscription stopped working, no later than `now`; `nil`
    /// while it works or isn't known.
    public static func endedAt(_ subscription: SubscriptionState?, now: Date) -> Date? {
        guard let subscription else { return nil }
        let ended: Date
        switch subscription.status {
        case .trial, .active:
            return nil
        case .gracePeriod:
            guard let graceEnd = subscription.gracePeriodEndsAt, graceEnd <= now else { return nil }
            ended = graceEnd
        case .billingRetry, .expired:
            ended = subscription.gracePeriodEndsAt ?? subscription.expiresAt ?? .distantPast
        case .none:
            ended = .distantPast
        }
        return min(ended, now)
    }

    /// Whether the subscription has ended by `now`.
    public static func hasEnded(_ subscription: SubscriptionState?, at now: Date) -> Bool {
        endedAt(subscription, now: now) != nil
    }

    /// The last time the subscription ended on this device, and when it came
    /// back. The store keeps only the subscription's latest state, which
    /// says nothing of a lapse once it works again, and days can be closed
    /// after that.
    struct Span: Codable, Equatable, Sendable {
        /// When it stopped working.
        var endedAt: Date
        /// When this device learned that it works again; `nil` until then.
        var backAt: Date?

        /// Whether the subscription was ended at any time in `day`. A day it
        /// ended or came back partway through counts.
        func touches(_ day: DayInterval) -> Bool {
            endedAt < day.end && (backAt.map { $0 >= day.start } ?? true)
        }

        /// Whether the subscription came back during `day`.
        func cameBack(in day: DayInterval) -> Bool {
            backAt.map(day.contains) ?? false
        }
    }

    /// `last` brought up to `now`: a lapse begins when the subscription is
    /// found ended, and is over when it is found working. One that is still
    /// running keeps the start it was first noted with.
    static func span(after last: Span?, subscription: SubscriptionState?, now: Date) -> Span? {
        guard let subscription else { return last }
        if let ended = endedAt(subscription, now: now) {
            if let last, last.backAt == nil { return last }
            return Span(endedAt: ended)
        }
        guard var over = last, over.backAt == nil else { return last }
        // When the state was read, not when this ran: a run can come later.
        over.backAt = max(over.endedAt, min(subscription.checkedAt, now))
        return over
    }
}

extension StoreKey where Value == SubscriptionLapse.Span? {
    /// `nil` until the subscription first ended on this device.
    static var subscriptionLapse: StoreKey { StoreKey(.device, "subscription-lapse.json") { nil } }
}
