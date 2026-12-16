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

    /// Whether `day` counts as lapsed when it is closed at `now`: the
    /// subscription had ended before the day did. A day it ended partway
    /// through is lapsed, as it would be if closed on time.
    static func isLapsed(_ day: DayInterval, subscription: SubscriptionState?, now: Date) -> Bool {
        guard let ended = endedAt(subscription, now: now) else { return false }
        return ended < day.end
    }
}
