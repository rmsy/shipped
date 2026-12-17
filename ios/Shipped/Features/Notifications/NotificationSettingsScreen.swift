// NotificationSettingsScreen.swift
import SharedKit
import SwiftUI
import UIKit

/// Notifications in Settings, from its boards: the style (Every commit,
/// Only big moments, Never) and "Notify on this iPhone". Each change saves
/// at once through `NotificationService`, which asks iOS first when the
/// change calls for it. When notifications are off in iOS, the style reads
/// Never and a quiet note offers iOS Settings in place of the choices.
///
/// The board's "Your other devices" list is left out: no device knows the
/// others' switches (#120's pull request has the follow-up).
struct NotificationSettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.notificationSystem) private var systemOverride
    @Environment(\.scenePhase) private var scenePhase

    /// What iOS allows, once read; `nil` before.
    @State private var permission: NotificationPermission?
    /// The switch as the user just set it, while that saves.
    @State private var switchSaving: Bool?
    @State private var busy = false
    @State private var saveFailed = false

    private var service: NotificationService {
        NotificationService(model: model, system: systemOverride)
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Notifications", tableName: "Notifications",
                         comment: "Title of the Notifications screen in Settings.")
                        .shippedFont(.screenTitle)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if permission == .denied {
                        ShippedList {
                            ValueRow(styleTitle, value: choiceTitle(choice))
                                .accessibilityIdentifier("notifications.style")
                        }
                        .padding(.top, Spacing.card)
                        OffInIOSNote()
                            .padding(.top, Spacing.m)
                    } else {
                        choices
                            .padding(.top, Spacing.card)
                    }
                    if saveFailed {
                        Text("Couldn’t save. Try again.", tableName: "Notifications",
                             comment: "Notifications: under the choices, when saving a change failed.")
                            .shippedFont(.message)
                            .foregroundStyle(.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, Spacing.m)
                            .accessibilityIdentifier("notifications.saveFailed")
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .shippedAnimation(Motion.fade, value: saveFailed)
        .shippedAnimation(Motion.fade, value: permission)
        .notificationPrompts(service.system)
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Back from iOS Settings, the page follows what changed there.
            guard phase == .active else { return }
            Task { permission = await service.follow() }
        }
        .testMarker("notifications")
    }

    private var choice: NotificationChoice { model.settings.notifications.value }

    private var choices: some View {
        ShippedList {
            Menu {
                Picker(selection: Binding(get: { choice }, set: { choose($0) })) {
                    ForEach(NotificationChoice.allCases, id: \.self) { option in
                        choiceTitle(option).tag(option)
                    }
                } label: {
                    styleTitle
                }
            } label: {
                ValueRow(styleTitle, value: choiceTitle(choice))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityIdentifier("notifications.style")
            if model.device != nil {
                ToggleRow(thisDeviceTitle, isOn: Binding(
                    get: { switchSaving ?? model.device?.notifyOnThisDevice ?? false },
                    set: { setSwitch($0) }
                ))
                .disabled(busy)
                .accessibilityIdentifier("notifications.thisDevice")
            }
        }
    }

    private func choose(_ option: NotificationChoice) {
        run { permission = try await service.choose(option) }
    }

    private func setSwitch(_ on: Bool) {
        switchSaving = on
        run { permission = try await service.setNotifyOnThisDevice(on) }
    }

    /// One change at a time, which may wait on Apple's prompt.
    private func run(_ change: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        saveFailed = false
        Task {
            do {
                try await change()
            } catch {
                saveFailed = true
            }
            switchSaving = nil
            busy = false
        }
    }

    private var styleTitle: Text {
        Text("Style", tableName: "Notifications", comment: "Notifications: the row that picks how often Shipped notifies.")
    }

    private var thisDeviceTitle: Text {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return Text("Notify on this iPad", tableName: "Notifications",
                        comment: "Notifications: the switch for whether this iPad shows notifications.")
        }
        return Text("Notify on this iPhone", tableName: "Notifications",
                    comment: "Notifications: the switch for whether this iPhone shows notifications.")
    }

    /// The styles' names here. Settings' row has its own, shorter ones
    /// (`SettingsText.notifications`): a new style needs both.
    private func choiceTitle(_ choice: NotificationChoice) -> Text {
        switch choice {
        case .everyCommit:
            return Text("Every commit", tableName: "Notifications",
                        comment: "Notifications: the style that notifies on each counted commit.")
        case .bigMoments:
            return Text("Only big moments", tableName: "Notifications",
                        comment: "Notifications: the style that notifies when the goal is met and on streak milestones.")
        case .never:
            return Text("Never", tableName: "Notifications", comment: "Notifications: the style that never notifies.")
        }
    }
}

/// The quiet note when notifications are off in iOS, with a button to
/// Shipped's notification settings there.
private struct OffInIOSNote: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text("Notifications for Shipped are off in iOS Settings.", tableName: "Notifications",
                 comment: "Notifications: the note when notifications are turned off for Shipped in iOS.")
                .shippedFont(.message)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            } label: {
                Text("Open iOS Settings", tableName: "Notifications",
                     comment: "Notifications: under the note, the button that opens Shipped's notification settings in iOS.")
                    .shippedFont(.footnote)
                    .foregroundStyle(.textPrimary)
                    .underline()
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: Size.minimumHitTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("notifications.openSettings")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .testMarker("notifications.offInIOS")
    }
}

#if DEBUG
#Preview("Allowed") { NotificationSettingsScreen().onFixture(.threeOfFive) }
#Preview("Off in iOS") {
    NotificationSettingsScreen()
        .environment(\.notificationSystem, FakeNotificationSystem(.denied))
        .onFixture(.threeOfFive)
}
#endif
