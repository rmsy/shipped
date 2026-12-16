// SettingsPageScreen.swift
import SwiftUI

/// Settings' own pages: the daily goal, which days count, when the day
/// ends, and the locked apps.
///
/// A stub until #118, which builds them to match the design reference.
struct SettingsPageScreen: View {
    let page: SettingsPage

    var body: some View {
        ScreenStub(title: title, ticket: 118)
    }

    private var title: Text {
        switch page {
        case .goal:
            return Text("Daily goal", tableName: "Settings", comment: "Title of the daily goal page in Settings.")
        case .days:
            return Text("Days", tableName: "Settings", comment: "Title of the page in Settings for which days count.")
        case .dayEnd:
            return Text("Day ends", tableName: "Settings", comment: "Title of the page in Settings for when the day ends.")
        case .lockedApps:
            return Text("Locked apps", tableName: "Settings", comment: "Title of the locked apps page in Settings.")
        }
    }
}
