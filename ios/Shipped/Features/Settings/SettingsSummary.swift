// SettingsSummary.swift
import Foundation
import FamilyControls
import SharedKit

/// The short values Settings shows beside its rows, worked out from the
/// model's data. Pure: the views turn them into text.
enum SettingsSummary {
    /// How the counting days read: "Every day", "Mon to Fri", or a list.
    enum Days: Equatable {
        case everyDay
        /// Three or more days in a row, in the locale's week order.
        case run(first: Weekday, last: Weekday)
        /// Any other set, in the locale's week order.
        case list([Weekday])
    }

    /// The week in the locale's order, starting on its first weekday
    /// (`Calendar.firstWeekday`: 1 is Sunday, 2 is Monday).
    static func week(firstWeekday: Int) -> [Weekday] {
        let first = Weekday(calendarWeekday: firstWeekday) ?? .monday
        return Weekday.allCases.sorted { $0.days(after: first) < $1.days(after: first) }
    }

    static func days(_ days: Set<Weekday>, firstWeekday: Int) -> Days {
        let week = week(firstWeekday: firstWeekday)
        let ordered = week.filter(days.contains)
        guard ordered.count < 7 else { return .everyDay }
        if ordered.count >= 3, let first = ordered.first, let last = ordered.last,
           let start = week.firstIndex(of: first), let end = week.firstIndex(of: last),
           end - start + 1 == ordered.count {
            return .run(first: first, last: last)
        }
        return .list(ordered)
    }

    /// The weekday's name from one of Calendar's symbol arrays
    /// (`shortStandaloneWeekdaySymbols` and the like), which start on
    /// Sunday.
    static func name(of day: Weekday, in symbols: [String]) -> String {
        let index = day.days(after: .sunday)
        return symbols.indices.contains(index) ? symbols[index] : ""
    }

    /// What this device's picks hold.
    struct Picks: Equatable {
        var apps: Int
        var categories: Int
        var websites: Int

        var isEmpty: Bool { apps == 0 && categories == 0 && websites == 0 }
    }

    static func picks(in selection: FamilyActivitySelection) -> Picks {
        Picks(apps: selection.applicationTokens.count, categories: selection.categoryTokens.count,
              websites: selection.webDomainTokens.count)
    }

    /// The picks in `DeviceSetup.appSelection` (a `FamilyActivitySelection`
    /// as JSON), or `nil` when there are none or they can't be read back.
    static func picks(_ selection: Data?) -> Picks? {
        decodeSelection(selection).map { picks(in: $0) }
    }

    static func decodeSelection(_ data: Data?) -> FamilyActivitySelection? {
        data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
    }

    static func encodeSelection(_ selection: FamilyActivitySelection) throws -> Data {
        try JSONEncoder().encode(selection)
    }

    /// How many of the listed repos count, by the rule counting uses
    /// (`Filters.includes`): a repo's own switch wins over its org's.
    struct Repos: Equatable {
        var counting: Int
        var listed: Int
    }

    /// `nil` while the list is empty, as before any device has read it.
    static func repos(_ settings: UserSettings, catalog: RepoCatalog) -> Repos? {
        guard !catalog.repos.isEmpty else { return nil }
        let counting = catalog.repos.count(where: { Filters.includes(repo: $0.fullName, settings: settings) })
        return Repos(counting: counting, listed: catalog.repos.count)
    }

    /// The emergency pass's row value.
    enum Pass: Equatable {
        case oneLeft
        case running
        case noneLeft
    }

    static func pass(_ availability: PassAvailability?) -> Pass? {
        switch availability {
        case .available: return .oneLeft
        case .running: return .running
        case .used: return .noneLeft
        case nil: return nil
        }
    }

    /// The subscription's row value: its plan while it is paid up, or
    /// how it stands.
    enum Subscription: Equatable {
        case plan(CurrentPlan)
        /// A free trial, whatever the plan, so the charge after it is no
        /// surprise (Isaac, December 22, 2026).
        case trial
        /// Paid up, on a plan not known yet (offline at launch).
        case active
        case paymentProblem
        case ended
    }

    /// The row reads the same standing as the Subscription page
    /// (`SubscriptionStanding`), so the two never disagree: ended by the
    /// lock's rule (`SubscriptionLapse`), never subscribed included, and
    /// lifetime access whether or not the plan is known yet.
    static func subscription(_ state: SubscriptionState?, plan: CurrentPlan?, now: Date) -> Subscription? {
        subscription(SubscriptionStanding(state, now: now), plan: plan)
    }

    /// `nil` before the App Store has answered. A payment problem and an
    /// end say so over the plan, and so does a trial. A subscription with
    /// an end date shows a yearly or monthly plan, never lifetime, as the
    /// page does.
    static func subscription(_ standing: SubscriptionStanding, plan: CurrentPlan?) -> Subscription? {
        switch standing {
        case .unknown: return nil
        case .trial: return .trial
        case .active: return recurring(plan).map(Subscription.plan) ?? .active
        case .lifetime: return .plan(.lifetime)
        case .paymentProblem: return .paymentProblem
        case .ended: return .ended
        }
    }

    /// Yearly or monthly, the App Store plans, as the page's plan row
    /// (`SubscriptionScreen.planName`) reads them.
    private static func recurring(_ plan: CurrentPlan?) -> CurrentPlan? {
        plan.flatMap { Plan($0) }.map { CurrentPlan($0) }
    }

    /// The day end as a time on the day containing `now`, for formatting
    /// in the locale ("4:00 AM", "04:00").
    static func time(of dayEnd: DayEnd, near now: Date, timeZone: TimeZone) -> Date {
        DayKey(containing: now, in: timeZone)?
            .time(minutesAfterMidnight: dayEnd.minutesAfterMidnight, in: timeZone) ?? now
    }
}
