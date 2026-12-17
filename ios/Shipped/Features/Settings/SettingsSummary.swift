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
        let mondayFirst = Weekday.allCases
        // Weekday.allCases starts on Monday, which is Calendar's 2.
        let start = ((firstWeekday - 2) % 7 + 7) % 7
        return Array(mondayFirst[start...] + mondayFirst[..<start])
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

    /// The index of a weekday in Calendar's symbol arrays, which start on
    /// Sunday.
    static func symbolIndex(_ day: Weekday) -> Int {
        switch day {
        case .sunday: return 0
        case .monday: return 1
        case .tuesday: return 2
        case .wednesday: return 3
        case .thursday: return 4
        case .friday: return 5
        case .saturday: return 6
        }
    }

    /// What this device's picks hold.
    struct Picks: Equatable {
        var apps: Int
        var categories: Int
        var websites: Int

        var isEmpty: Bool { apps == 0 && categories == 0 && websites == 0 }
    }

    /// The picks in `DeviceSetup.appSelection` (a `FamilyActivitySelection`
    /// as JSON), or `nil` when there are none or they can't be read back.
    static func picks(_ selection: Data?) -> Picks? {
        guard let selection = decodeSelection(selection) else { return nil }
        return Picks(apps: selection.applicationTokens.count, categories: selection.categoryTokens.count,
                     websites: selection.webDomainTokens.count)
    }

    static func decodeSelection(_ data: Data?) -> FamilyActivitySelection? {
        data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
    }

    static func encodeSelection(_ selection: FamilyActivitySelection) -> Data? {
        try? JSONEncoder().encode(selection)
    }

    /// Whether every repo counts, or some are switched off. The number of
    /// repos ("12 of 14") needs the repo list, which the model doesn't
    /// carry yet.
    enum WhatCounts: Equatable {
        case allRepos
        case someRepos
    }

    static func whatCounts(_ settings: UserSettings) -> WhatCounts {
        let ownerOff = settings.ownerSwitches.values.contains { $0.value == false }
        let repoOff = settings.repoSwitches.values.contains { $0.value == false }
        return ownerOff || repoOff ? .someRepos : .allRepos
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

    /// The subscription's row value. Which plan ("Yearly") isn't in
    /// `SubscriptionState`, so the row says how it stands instead.
    enum Subscription: Equatable {
        case trial
        case active
        case paymentProblem
        case ended
    }

    static func subscription(_ state: SubscriptionState?) -> Subscription? {
        switch state?.status {
        case .trial: return .trial
        case .active: return .active
        case .gracePeriod, .billingRetry: return .paymentProblem
        case .expired: return .ended
        // Never subscribed (`Status.none`), or not read yet.
        case .some(.none), nil: return nil
        }
    }

    /// The day end as a time on the day containing `now`, for formatting
    /// in the locale ("4:00 AM", "04:00").
    static func time(of dayEnd: DayEnd, near now: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let minutes = dayEnd.minutesAfterMidnight
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: now) ?? now
    }
}
