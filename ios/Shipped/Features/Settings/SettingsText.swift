// SettingsText.swift
import SwiftUI
import SharedKit

/// The words for Settings' row values, in the user's locale: weekday names,
/// times and lists follow it, and every count has its plural forms in
/// Settings.xcstrings.
struct SettingsText {
    let calendar: Calendar
    let timeZone: TimeZone
    let now: Date

    func goal(_ goal: Int) -> Text {
        Text("\(goal) commits", tableName: "Settings", comment: "Settings: the daily goal row's value, as '5 commits'.")
    }

    func days(_ days: Set<Weekday>) -> Text {
        switch SettingsSummary.days(days, firstWeekday: calendar.firstWeekday) {
        case .everyDay:
            return Text("Every day", tableName: "Settings", comment: "Settings: the Days row's value when every day counts.")
        case .run(let first, let last):
            return Text("\(short(first)) to \(short(last))", tableName: "Settings",
                        comment: "Settings: the Days row's value for days in a row, as 'Mon to Fri'.")
        case .list(let days):
            return Text(verbatim: days.map(short).formatted(.list(type: .and)))
        }
    }

    func dayEnd(_ dayEnd: DayEnd) -> Text {
        Text(verbatim: time(dayEnd))
    }

    /// A day end as a time in the locale: "4:00 AM", "04:00".
    func time(_ dayEnd: DayEnd) -> String {
        let time = SettingsSummary.time(of: dayEnd, near: now, timeZone: timeZone)
        var style = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone)
        style.locale = calendar.locale ?? .current
        return time.formatted(style)
    }

    func picks(_ picks: SettingsSummary.Picks?) -> Text {
        guard let picks, !picks.isEmpty else {
            return Text("None", tableName: "Settings", comment: "Settings: the Locked apps row's value when nothing is picked.")
        }
        var parts: [String] = []
        if picks.apps > 0 {
            parts.append(String(localized: "\(picks.apps) apps", table: "Settings",
                                comment: "Settings: in the Locked apps row's value, the number of apps, as '7 apps'."))
        }
        if picks.categories > 0 {
            parts.append(String(localized: "\(picks.categories) categories", table: "Settings",
                                comment: "Settings: in the Locked apps row's value, the number of app categories, as '2 categories'."))
        }
        if picks.websites > 0 {
            parts.append(String(localized: "\(picks.websites) websites", table: "Settings",
                                comment: "Settings: in the Locked apps row's value, the number of websites, as '3 websites'."))
        }
        return Text(verbatim: parts.formatted(.list(type: .and)))
    }

    func accounts(_ count: Int) -> Text {
        Text("\(count) accounts", tableName: "Settings",
             comment: "Settings: the GitHub accounts row's value, the number of linked accounts, as '2 accounts'.")
    }

    func whatCounts(_ value: SettingsSummary.WhatCounts) -> Text {
        switch value {
        case .allRepos:
            return Text("All repos", tableName: "Settings", comment: "Settings: the What counts row's value when every repo counts.")
        case .someRepos:
            return Text("Some repos", tableName: "Settings",
                        comment: "Settings: the What counts row's value when some repos or orgs are switched off.")
        }
    }

    func notifications(_ choice: NotificationChoice) -> Text {
        switch choice {
        case .everyCommit:
            return Text("Every commit", tableName: "Settings", comment: "Settings: the Notifications row's value.")
        case .bigMoments:
            return Text("Big moments", tableName: "Settings", comment: "Settings: the Notifications row's value.")
        case .never:
            return Text("Never", tableName: "Settings", comment: "Settings: the Notifications row's value.")
        }
    }

    func pass(_ pass: SettingsSummary.Pass) -> Text {
        switch pass {
        case .oneLeft:
            return Text("1 left", tableName: "Settings",
                        comment: "Settings: the Emergency pass row's value when this week's pass is unused.")
        case .running:
            return Text("On now", tableName: "Settings",
                        comment: "Settings: the Emergency pass row's value while a pass is running.")
        case .noneLeft:
            return Text("None left", tableName: "Settings",
                        comment: "Settings: the Emergency pass row's value once this week's pass is used.")
        }
    }

    func subscription(_ subscription: SettingsSummary.Subscription) -> Text {
        switch subscription {
        case .plan(.yearly):
            return Text("Yearly", tableName: "Settings", comment: "Settings: the Subscription row's value on the yearly plan.")
        case .plan(.monthly):
            return Text("Monthly", tableName: "Settings", comment: "Settings: the Subscription row's value on the monthly plan.")
        case .plan(.lifetime):
            return Text("Lifetime", tableName: "Settings",
                        comment: "Settings: the Subscription row's value with access that never ends, as testers get.")
        case .trial:
            return Text("Free trial", tableName: "Settings", comment: "Settings: the Subscription row's value during the trial.")
        case .active:
            return Text("Active", tableName: "Settings", comment: "Settings: the Subscription row's value while subscribed.")
        case .paymentProblem:
            return Text("Payment problem", tableName: "Settings",
                        comment: "Settings: the Subscription row's value when a renewal payment failed.")
        case .ended:
            return Text("Ended", tableName: "Settings", comment: "Settings: the Subscription row's value once it ended.")
        }
    }

    /// A number or time in a tracked numeral style, with no tracking after
    /// its last glyph: negative tracking there makes the text narrower than
    /// its ink, and at large sizes the last glyph is cut off (as You does,
    /// until #241 moves this into the design system).
    static func numeral(_ string: String) -> Text {
        guard let last = string.last else { return Text(verbatim: string) }
        return Text(verbatim: String(string.dropLast())) + Text(verbatim: String(last)).tracking(0)
    }

    /// The short weekday name ("Mon"), standalone, as the locale writes it.
    private func short(_ day: Weekday) -> String {
        SettingsSummary.name(of: day, in: calendar.shortStandaloneWeekdaySymbols)
    }
}
