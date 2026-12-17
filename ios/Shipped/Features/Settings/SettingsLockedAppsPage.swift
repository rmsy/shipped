// SettingsLockedAppsPage.swift
import SwiftUI
import FamilyControls
import SharedKit

/// The apps, categories and websites that lock on this device, in Apple's
/// own picker. Not drawn on the boards. Saving puts the shield on the new
/// picks at once if today is locked: the store runs the lock decision.
/// Each device has its own picks; they never sync. Done says first when the
/// new picks lock apps that are open now.
struct SettingsLockedAppsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// The picks being edited; `nil` until the page first appears.
    @State private var draft: FamilyActivitySelection?
    /// Whether the last Done failed to save.
    @State private var saveFailed = false

    var body: some View {
        let selection = draft ?? saved
        VStack(alignment: .leading, spacing: 0) {
            Text("Which apps lock?", tableName: "Settings", comment: "Locked apps page: the headline.")
                .shippedFont(.headline)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.screen)
            FamilyActivityPicker(selection: Binding(get: { selection }, set: { draft = $0 }))
                .frame(maxHeight: .infinity)
                .padding(.top, Spacing.m)
            SettingsDoneButton(locksAgain: locksAgain(selection), canSave: !isEmpty(selection),
                               saveFailed: saveFailed) { save(selection) }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.m)
        }
        .padding(.vertical, Spacing.m)
        .background(.canvas)
        .testMarker("settings.page.lockedApps")
        .onAppear { draft = draft ?? saved }
    }

    /// This device's picks as saved, or none.
    private var saved: FamilyActivitySelection {
        SettingsSummary.decodeSelection(model.device?.appSelection) ?? FamilyActivitySelection()
    }

    /// No picks would leave nothing to lock, so Done waits for one.
    private func isEmpty(_ selection: FamilyActivitySelection) -> Bool {
        selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
    }

    private func locksAgain(_ selection: FamilyActivitySelection) -> Bool {
        guard selection != saved, let data = SettingsSummary.encodeSelection(selection) else { return false }
        return SettingsLockCheck.locksAgain(picks: data, snapshot: model.snapshot, now: model.now,
                                            timeZone: model.timeZone)
    }

    private func save(_ selection: FamilyActivitySelection) {
        do {
            if selection != saved {
                guard let data = SettingsSummary.encodeSelection(selection) else {
                    saveFailed = true
                    return
                }
                try model.changeDevice { device in
                    device.appSelection = data
                }
            }
            router.dismiss()
        } catch {
            saveFailed = true
        }
    }
}

#if DEBUG
#Preview("Picks") { SettingsLockedAppsPage().onFixture(.threeOfFive) }
#endif
