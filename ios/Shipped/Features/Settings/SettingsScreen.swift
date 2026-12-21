// SettingsScreen.swift
import SwiftUI
import SharedKit

/// Settings, from its board: the goal, days, day end and locked apps, which
/// open Settings' own pages, then the way into everything else, each row
/// with a short current value. The board's "App icon" row is left out:
/// app icons as rewards are not in v1. It reads the model, so a setting
/// changed on another device shows here at once.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.calendar) private var calendar

    private let title = Text("Settings", tableName: "Settings", comment: "Title of Settings.")

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if EdgeDemo.option != .navbar {
                        title
                            .shippedFont(.screenTitle)
                            .foregroundStyle(.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    rows
                        .padding(.top, Spacing.card)
                    Spacer(minLength: Spacing.xl)
                    if let note = ICloudNote(model.iCloudStatus) {
                        ICloudNoteView(note: note)
                            .padding(.bottom, Spacing.l)
                    }
                    version
                        .shippedFont(.caption)
                        .foregroundStyle(.textSecondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                .edgeDemoFade(under: proxy.safeAreaInsets.top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .edgeDemo()
        }
        .background(.canvas)
        .edgeDemoTitle(title, large: true)
    }

    private var rows: some View {
        let text = SettingsText(calendar: calendar, timeZone: model.timeZone, now: model.now)
        return ShippedList {
            row(Text("Daily goal", tableName: "Settings", comment: "Title of the daily goal page in Settings."),
                value: text.goal(model.goal), to: .settingsPage(.goal), id: "goal")
            row(Text("Days", tableName: "Settings", comment: "Title of the page in Settings for which days count."),
                value: text.days(model.settings.countingDays.value.days), to: .settingsPage(.days), id: "days")
            row(Text("Day ends", tableName: "Settings", comment: "Title of the page in Settings for when the day ends."),
                value: text.dayEnd(model.settings.dayEnd.value), to: .settingsPage(.dayEnd), id: "dayEnd")
            row(Text("Locked apps", tableName: "Settings", comment: "Title of the locked apps page in Settings."),
                value: text.picks(SettingsSummary.picks(model.device?.appSelection)), to: .settingsPage(.lockedApps),
                id: "lockedApps")
            row(Text("GitHub accounts", tableName: "Settings", comment: "Settings: the row that opens GitHub accounts."),
                value: text.accounts(model.accounts.count), to: .accounts, id: "accounts")
            row(Text("What counts", tableName: "Settings", comment: "Settings: the row that opens What counts."),
                value: text.whatCounts(SettingsSummary.whatCounts(model.settings)), to: .whatCounts, id: "whatCounts")
            row(Text("Notifications", tableName: "Settings", comment: "Settings: the row that opens Notifications."),
                value: text.notifications(model.settings.notifications.value), to: .notifications, id: "notifications")
            row(Text("Emergency pass", tableName: "Settings", comment: "Settings: the row that opens Emergency pass."),
                value: SettingsSummary.pass(model.pass).map(text.pass), to: .emergencyPass, id: "emergencyPass")
            row(Text("Subscription", tableName: "Settings", comment: "Settings: the row that opens Subscription."),
                value: SettingsSummary.subscription(model.subscription, plan: model.plan, now: model.now)
                    .map(text.subscription),
                to: .subscription, id: "subscription")
            row(Text("Help and feedback", tableName: "Settings", comment: "Settings: the row that opens Help and feedback."),
                value: nil, to: .help, id: "help")
        }
    }

    private func row(_ title: Text, value: Text?, to route: Route, id: String) -> some View {
        Button {
            router.show(route)
        } label: {
            ValueRow(title, value: value)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.row.\(id)")
    }

    private var version: Text {
        let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return Text("Shipped \(number)", tableName: "Settings",
                    comment: "Settings: at the bottom, the app's name and version, as 'Shipped 1.0'.")
    }
}

#if DEBUG
#Preview("Two accounts") { SettingsScreen().onFixture(.twoAccounts) }
#Preview("iCloud off") {
    SettingsScreen().iCloudStatus(.signedOut).onFixture(.threeOfFive)
}
#endif
