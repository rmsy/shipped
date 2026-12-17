// PaywallText.swift
// What the paywall and the trial reminder say about a plan, built from the
// store's price and periods, never from written-in prices. Placeholder copy
// from the boards until Isaac approves it (#129).
import Foundation

enum PaywallText {
    /// How many days before the trial ends the reminder comes.
    static let reminderDaysBefore = TrialReminder.daysBefore

    /// The plan's name on its row: "Yearly".
    static func name(_ plan: Plan) -> String {
        switch plan {
        case .yearly:
            return String(localized: "Yearly", table: "Paywall", comment: "Paywall: the yearly plan's name on its row.")
        case .monthly:
            return String(localized: "Monthly", table: "Paywall", comment: "Paywall: the monthly plan's name on its row.")
        }
    }

    /// The billed price and how often: "$29.99 a year".
    static func billed(_ offer: PlanOffer) -> String {
        let price = offer.price
        let count = offer.period.value
        switch (offer.period.unit, count) {
        case (.year, 1):
            return String(localized: "\(price) a year", table: "Paywall",
                          comment: "Paywall: a price billed every year, as '$29.99 a year'.")
        case (.month, 1):
            return String(localized: "\(price) a month", table: "Paywall",
                          comment: "Paywall: a price billed every month, as '$4.99 a month'.")
        case (.week, 1):
            return String(localized: "\(price) a week", table: "Paywall",
                          comment: "Paywall: a price billed every week, as '$1.99 a week'.")
        case (.day, 1):
            return String(localized: "\(price) a day", table: "Paywall",
                          comment: "Paywall: a price billed every day, as '$0.99 a day'.")
        case (.year, _):
            return String(localized: "\(price) every \(count) years", table: "Paywall",
                          comment: "Paywall: a price billed every few years, as '$49.99 every 2 years'.")
        case (.month, _):
            return String(localized: "\(price) every \(count) months", table: "Paywall",
                          comment: "Paywall: a price billed every few months, as '$12.99 every 3 months'.")
        case (.week, _), (.day, _):
            return String(localized: "\(price) every \(offer.period.days ?? count) days", table: "Paywall",
                          comment: "Paywall: a price billed every few days or weeks, as '$2.99 every 14 days'.")
        }
    }

    /// A free trial's length: "7 days free".
    static func trialLength(_ trial: PlanPeriod) -> String {
        if let days = trial.days {
            return String(localized: "\(days) days free", table: "Paywall",
                          comment: "Paywall: a free trial's length, as '7 days free'.")
        }
        switch trial.unit {
        case .year:
            return String(localized: "\(trial.value) years free", table: "Paywall",
                          comment: "Paywall: a free trial's length in years, as '1 year free'.")
        default:
            return String(localized: "\(trial.value) months free", table: "Paywall",
                          comment: "Paywall: a free trial's length in months, as '1 month free'.")
        }
    }

    /// The headline: the selected plan's billed price, after its trial.
    static func headline(_ offer: PlanOffer) -> String {
        let billed = billed(offer)
        guard let trial = offer.trial else {
            return String(localized: "\(billed).", table: "Paywall",
                          comment: "Paywall headline for a plan with no trial: its billed price, as '$4.99 a month.'")
        }
        let free = trialLength(trial)
        return String(localized: "\(free), then \(billed).", table: "Paywall",
                      comment: "Paywall headline for a plan with a free trial, as '7 days free, then $29.99 a year.'")
    }

    /// Under the headline.
    static func detail(_ offer: PlanOffer) -> String {
        if offer.trial != nil {
            return String(localized: "Nothing to pay today. We’ll remind you \(reminderDaysBefore) days before your trial ends.",
                          table: "Paywall",
                          comment: "Paywall, under the headline of a plan with a free trial. The number is how many days before the trial ends the reminder comes.")
        }
        let count = offer.period.value
        switch (offer.period.unit, count) {
        case (.year, 1):
            return String(localized: "Renews every year.", table: "Paywall",
                          comment: "Paywall, under the headline of the yearly plan without a trial.")
        case (.month, 1):
            return String(localized: "Renews every month.", table: "Paywall",
                          comment: "Paywall, under the headline of the monthly plan.")
        case (.week, 1):
            return String(localized: "Renews every week.", table: "Paywall",
                          comment: "Paywall, under the headline of a weekly plan.")
        case (.day, 1):
            return String(localized: "Renews every day.", table: "Paywall",
                          comment: "Paywall, under the headline of a daily plan.")
        case (.year, _):
            return String(localized: "Renews every \(count) years.", table: "Paywall",
                          comment: "Paywall, under the headline of a plan billed every few years.")
        case (.month, _):
            return String(localized: "Renews every \(count) months.", table: "Paywall",
                          comment: "Paywall, under the headline of a plan billed every few months.")
        case (.week, _), (.day, _):
            return String(localized: "Renews every \(offer.period.days ?? count) days.", table: "Paywall",
                          comment: "Paywall, under the headline of a plan billed every few days or weeks.")
        }
    }

    /// The main button's label for the selected plan.
    static func subscribe(_ offer: PlanOffer?) -> String {
        guard let trial = offer?.trial else {
            return String(localized: "Subscribe", table: "Paywall", comment: "Paywall: the main button, for a plan with no trial.")
        }
        if trial.days == 7 {
            return String(localized: "Start my free week", table: "Paywall",
                          comment: "Paywall: the main button, for a plan with a 7-day free trial.")
        }
        return String(localized: "Start my free trial", table: "Paywall",
                      comment: "Paywall: the main button, for a plan with a free trial other than a week.")
    }

    /// The trial reminder's notification.
    static func reminderBody(_ offer: PlanOffer) -> String {
        let billed = billed(offer)
        return String(localized: "Your free trial ends in \(reminderDaysBefore) days. Then it’s \(billed).",
                      table: "Paywall",
                      comment: "The trial reminder notification. The number is how many days are left; then the plan's billed price, as '$29.99 a year'.")
    }
}
