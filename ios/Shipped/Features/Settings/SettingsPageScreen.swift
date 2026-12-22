// SettingsPageScreen.swift
import SwiftUI
import SharedKit

/// Settings' own pages: the daily goal, which days count, when the day
/// ends, and the locked apps. Each edits a copy and saves it with Done;
/// going back leaves the setting as it was.
struct SettingsPageScreen: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .goal: SettingsGoalPage()
        case .days: SettingsDaysPage()
        case .dayEnd: SettingsDayEndPage()
        case .lockedApps: SettingsLockedAppsPage()
        }
    }
}

/// A Settings page as the Days and Day ends boards draw it: a headline, a
/// line under it, the control low on the page, then Done. When saving
/// would lock the apps again, a line above Done says so first.
struct SettingsPageLayout<Control: View>: View {
    let headline: Text
    var lede: Text?
    /// Whether saving now locks apps that are open.
    var locksAgain = false
    var canSave = true
    /// The page's name, for UI tests: "settings.page.goal".
    let marker: String
    /// Saves the page; Done then closes it.
    let done: () throws -> Void
    @ViewBuilder let control: Control

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    headline
                        .shippedFont(.headline)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let lede {
                        lede
                            .shippedFont(.lede)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, Spacing.s)
                    }
                    Spacer(minLength: Spacing.xl)
                    control
                    SettingsDoneButton(locksAgain: locksAgain, canSave: canSave, done: done)
                        .padding(.top, Spacing.xxl)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .testMarker(marker)
    }
}

/// Done, with the line that says saving locks the apps again above it.
/// It saves, then closes the page; if saving fails, the page stays open
/// and a line says so.
struct SettingsDoneButton: View {
    let locksAgain: Bool
    var canSave = true
    let done: () throws -> Void

    @Environment(Router.self) private var router
    /// Counts the failed saves, so each one is announced.
    @State private var failedSaves = 0

    private var saveFailed: Bool { failedSaves > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if locksAgain {
                Label {
                    Text(Self.locksAgainWords)
                } icon: {
                    Image(systemName: "lock.fill")
                }
                .shippedFont(.message)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("settings.locksAgain")
                .transition(.opacity)
            }
            if saveFailed {
                Text(Self.saveFailedWords)
                    .shippedFont(.message)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.saveFailed")
                    .transition(.opacity)
            }
            if canSave {
                Button {
                    do {
                        try done()
                        router.dismiss()
                    } catch {
                        failedSaves += 1
                    }
                } label: {
                    Text("Done", tableName: "Settings", comment: "Settings: the button that saves a page.")
                }
                .buttonStyle(.shippedPrimary)
                .accessibilityIdentifier("settings.done")
            } else {
                // A line rather than a dimmed button, which can't keep its
                // contrast.
                Text("Pick at least one app.", tableName: "Settings",
                     comment: "Locked apps page: in place of Done, while nothing is picked.")
                    .shippedFont(.message)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: Size.buttonHeight, alignment: .leading)
                    .accessibilityIdentifier("settings.nothingPicked")
            }
        }
        .shippedAnimation(Motion.fade, value: locksAgain)
        .shippedAnimation(Motion.fade, value: saveFailed)
        .shippedAnimation(Motion.fade, value: canSave)
        // The change that brings the line up speaks too, as the goal does
        // when it is adjusted.
        .announces(locksAgain ? [Self.locksAgainWords] : [], trigger: locksAgain, timing: .afterSpeech)
        .announces([Self.saveFailedWords], trigger: failedSaves)
    }

    static var locksAgainWords: String {
        String(localized: "Saving locks your apps again.", table: "Settings",
               comment: "Settings: above Done, when the change locks apps that are open now.")
    }

    static var saveFailedWords: String {
        String(localized: "Couldn’t save. Try again.", table: "Settings",
               comment: "Settings: above Done, when saving a page failed.")
    }
}
