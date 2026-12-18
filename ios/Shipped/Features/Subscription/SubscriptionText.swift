// SubscriptionText.swift
// What the Subscription page, the payment card and "Subscription ended"
// say. Placeholder copy from the boards (Payment problem, Subscription
// ended) until Isaac approves it (#129); the rest isn't drawn.
import Foundation
import SharedKit

struct SubscriptionText {
    let timeZone: TimeZone
    let now: Date
    var locale: Locale = .current

    /// A day as the boards write it: "December 26", with the year when it
    /// isn't this year's.
    func day(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).day()
        if DayKey(containing: date, in: timeZone)?.year != DayKey(containing: now, in: timeZone)?.year {
            style = style.year()
        }
        style.timeZone = timeZone
        return date.formatted(style.locale(locale))
    }

    // MARK: Payment problem

    static var paymentProblemTitle: String {
        String(localized: "Your payment didn’t go through.", table: "Subscription",
               comment: "Payment problem: the headline, and the card's title on Today.")
    }

    /// The board's line under the headline on the Subscription page.
    func paymentProblemDetail(accessEndsAt: Date?) -> String {
        guard let accessEndsAt else {
            return String(localized: "Apple couldn’t charge your card. Shipped keeps working while you sort it out.",
                          table: "Subscription",
                          comment: "Payment problem page: under the headline, when Apple gives no date access ends.")
        }
        let day = day(accessEndsAt)
        return String(localized: "Apple couldn’t charge your card. Shipped keeps working while you sort it out. Update your payment details by \(day).",
                      table: "Subscription",
                      comment: "Payment problem page: under the headline. The date access ends, as 'December 26'.")
    }

    /// The card's line on Today.
    func paymentCardDetail(accessEndsAt: Date?) -> String {
        guard let accessEndsAt else {
            return String(localized: "Shipped keeps working while you sort it out.", table: "Subscription",
                          comment: "Payment problem card on Today: its line, when Apple gives no date access ends.")
        }
        let day = day(accessEndsAt)
        return String(localized: "Shipped keeps working. Update your payment details by \(day).", table: "Subscription",
                      comment: "Payment problem card on Today: its line. The date access ends, as 'December 26'.")
    }

    static var updatePayment: String {
        String(localized: "Update payment", table: "Subscription",
               comment: "Opens Apple's payment details, after a renewal payment failed.")
    }

    static var notNow: String {
        String(localized: "Not now", table: "Subscription",
               comment: "Payment problem card on Today: hides the card.")
    }

    // MARK: Subscription ended

    static var endedEyebrow: String {
        String(localized: "Subscription ended", table: "Subscription",
               comment: "Subscription ended: the label at the top of the screen.")
    }

    static var endedHeadline: String {
        String(localized: "Your apps are unlocked.", table: "Subscription",
               comment: "Subscription ended: the headline.")
    }

    /// The line under the headline, with the streak when there is one.
    static func endedDetail(streak: Int?) -> String {
        guard let streak, streak > 0 else {
            return String(localized: "Shipped isn’t locking anything right now.", table: "Subscription",
                          comment: "Subscription ended: under the headline, with no streak to keep.")
        }
        return String(localized: "Shipped isn’t locking anything right now. Your \(streak)-day streak is safe, and it’s waiting for you.",
                      table: "Subscription",
                      comment: "Subscription ended: under the headline. The current streak's length in days, as '13'.")
    }

    static var stillRetrying: String {
        String(localized: "Apple is still trying to charge your card.", table: "Subscription",
               comment: "Subscription ended, while Apple still retries the payment: above Update payment.")
    }

    static var locksAgain: String {
        String(localized: "Your apps lock again until you hit today’s goal.", table: "Subscription",
               comment: "Subscription ended: above Resubscribe, when today counts and its goal isn't met.")
    }

    static var resubscribe: String {
        String(localized: "Resubscribe", table: "Subscription",
               comment: "Subscription ended: the button that buys the selected plan.")
    }

    static var loadFailed: String {
        String(localized: "Couldn’t load the plans.", table: "Subscription",
               comment: "Subscription ended: the plans' prices couldn't be loaded, as when offline.")
    }

    static var loadingPlans: String {
        String(localized: "Loading plans", table: "Subscription",
               comment: "VoiceOver: Subscription ended is loading the plans' prices.")
    }

    static var tryAgain: String {
        String(localized: "Try again", table: "Subscription",
               comment: "Subscription ended: loads the plans again after they couldn't be loaded.")
    }

    // MARK: The Subscription page

    static var pageTitle: String {
        String(localized: "Subscription", table: "Subscription", comment: "Title of the Subscription screen in Settings.")
    }

    /// The page's headline for each standing but a payment problem, which
    /// has the board's.
    static func headline(_ standing: SubscriptionStanding) -> String {
        switch standing {
        case .unknown:
            return String(localized: "Couldn’t check your subscription yet.", table: "Subscription",
                          comment: "Subscription page: the headline before the App Store has answered.")
        case .trial:
            return String(localized: "You’re on a free trial.", table: "Subscription",
                          comment: "Subscription page: the headline during the free trial.")
        case .active:
            return String(localized: "You’re subscribed.", table: "Subscription",
                          comment: "Subscription page: the headline while subscribed.")
        case .lifetime:
            return String(localized: "You have lifetime access.", table: "Subscription",
                          comment: "Subscription page: the headline for lifetime access, as TestFlight testers have.")
        case .paymentProblem:
            return paymentProblemTitle
        case .ended:
            return String(localized: "Your subscription ended.", table: "Subscription",
                          comment: "Subscription page: the headline once the subscription ended.")
        }
    }

    static var planLabel: String {
        String(localized: "Plan", table: "Subscription", comment: "Subscription page: the row naming the plan.")
    }

    /// The date row's label and value, if the standing has a date.
    func dateRow(_ standing: SubscriptionStanding) -> (label: String, value: String)? {
        switch standing {
        case .trial(let endsAt?):
            return (String(localized: "Trial ends", table: "Subscription",
                           comment: "Subscription page: the row with the day the free trial ends."), day(endsAt))
        case .active(let paidThrough?):
            return (String(localized: "Paid through", table: "Subscription",
                           comment: "Subscription page: the row with the day the paid period ends, renewing or not."),
                    day(paidThrough))
        case .paymentProblem(let accessEndsAt?):
            return (String(localized: "Access until", table: "Subscription",
                           comment: "Subscription page: during a payment problem, the row with the day access ends."),
                    day(accessEndsAt))
        case .ended(let at, _) where at != .distantPast:
            return (String(localized: "Ended", table: "Subscription",
                           comment: "Subscription page: the row with the day the subscription ended."), day(at))
        default:
            return nil
        }
    }

    static var manage: String {
        String(localized: "Manage subscription", table: "Subscription",
               comment: "Subscription page: opens Apple's Manage Subscriptions sheet.")
    }

    // MARK: Links

    static var restore: String {
        String(localized: "Restore", table: "Subscription", comment: "Restores a subscription bought before.")
    }

    static var restoreLabel: String {
        String(localized: "Restore purchases", table: "Subscription", comment: "VoiceOver: the Restore link.")
    }

    static var terms: String {
        String(localized: "Terms", table: "Subscription", comment: "Subscription ended: opens the Terms of Use.")
    }

    static var termsLabel: String {
        String(localized: "Terms of Use", table: "Subscription", comment: "VoiceOver: the Terms link.")
    }

    static var privacy: String {
        String(localized: "Privacy", table: "Subscription", comment: "Subscription ended: opens the Privacy Policy.")
    }

    static var privacyLabel: String {
        String(localized: "Privacy Policy", table: "Subscription", comment: "VoiceOver: the Privacy link.")
    }

    static var working: String {
        String(localized: "Working", table: "Subscription",
               comment: "VoiceOver: on a button while a purchase or restore runs.")
    }
}
