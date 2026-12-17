// SettingsLockedAppsPage.swift
import SwiftUI
import FamilyControls
import SharedKit

/// The apps, categories and websites that lock on this device, in Apple's
/// own picker. Not drawn on the boards. Saving puts the shield on the new
/// picks at once if today is locked: the store runs the lock decision.
/// Each device has its own picks; they never sync.
struct SettingsLockedAppsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// The picks being edited; `nil` until the page first appears.
    @State private var draft: FamilyActivitySelection?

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
            SettingsDoneButton(locksAgain: false, canSave: !isEmpty(selection)) { save(selection) }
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

    private func save(_ selection: FamilyActivitySelection) {
        if selection != saved, let data = SettingsSummary.encodeSelection(selection) {
            try? model.changeDevice { device in
                device.appSelection = data
            }
        }
        router.dismiss()
    }
}

#if DEBUG
#Preview("Picks") { SettingsLockedAppsPage().onFixture(.threeOfFive) }
#endif
