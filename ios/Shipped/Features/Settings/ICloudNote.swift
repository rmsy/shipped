// ICloudNote.swift
import SharedKit
import SwiftUI
import UIKit

/// Why this device isn't syncing through iCloud, for the quiet note at the
/// bottom of Settings (the "iCloud off" board).
enum ICloudNote: Equatable, Sendable {
    /// No iCloud account, or iCloud is off or restricted for Shipped.
    case off
    /// The user's iCloud storage is full.
    case full
    /// The user deleted Shipped's data from iCloud: this device syncs
    /// nothing until they turn sync back on.
    case paused
    /// The device is signed in to a different iCloud account than Shipped
    /// last synced with: it syncs nothing until the user chooses to add its
    /// data to the new one.
    case switchedAccount

    /// The note for iCloud sync's status, or `nil` when there is nothing to
    /// say: it syncs, it hasn't checked yet, or iCloud is out of reach for a
    /// moment (sync starts again by itself).
    init?(_ status: CloudSyncStatus) {
        switch status {
        case .signedOut, .restricted: self = .off
        case .full: self = .full
        case .deletedInICloud: self = .paused
        case .differentAccount: self = .switchedAccount
        case .starting, .on, .unavailable: return nil
        }
    }
}

#if DEBUG
extension View {
    /// Shows iCloud sync as `status`, on a fixture, where sync never runs:
    /// for the scene launcher and previews, inside the fixture's host.
    func iCloudStatus(_ status: CloudSyncStatus) -> some View {
        modifier(ICloudStatusStandIn(status: status))
    }
}

private struct ICloudStatusStandIn: ViewModifier {
    let status: CloudSyncStatus
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.onAppear { model.iCloud = .fixed(status) }
    }
}
#endif

/// The note: a line saying what isn't syncing, and a button to iOS
/// Settings, where iCloud is turned on or storage is freed. Once the user
/// deleted Shipped's data from iCloud, the button syncs again. After they
/// switched iCloud accounts, it syncs with the new one, after asking.
struct ICloudNoteView: View {
    let note: ICloudNote

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var confirmingMerge = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            message
                .shippedFont(.message)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                act()
            } label: {
                button
                    .shippedFont(.footnote)
                    .foregroundStyle(.textPrimary)
                    .underline()
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: Size.minimumHitTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(buttonID)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .testMarker("settings.iCloud")
        // An alert, not a confirmation dialog, which hides its cancel button
        // where it shows as a popover.
        .alert(mergeQuestion, isPresented: $confirmingMerge) {
            Button { Task { await model.mergeICloudAccounts() } } label: {
                Text("Add history", tableName: "Settings",
                     comment: "Settings, asking after the user switched iCloud accounts: adds this device's data to the new account and syncs with it.")
            }
            Button(role: .cancel) {} label: {
                Text("Not now", tableName: "Settings",
                     comment: "Settings, asking after the user switched iCloud accounts: closes the question and changes nothing.")
            }
        }
    }

    private var buttonID: String {
        switch note {
        case .off, .full: "settings.iCloud.open"
        case .paused: "settings.iCloud.resume"
        case .switchedAccount: "settings.iCloud.merge"
        }
    }

    private func act() {
        switch note {
        case .off, .full:
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        case .paused:
            Task { await model.resumeICloudSync() }
        case .switchedAccount:
            confirmingMerge = true
        }
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private var message: Text {
        switch (note, isPad) {
        case (.off, false):
            return Text("iCloud is off, so your settings and history stay on this iPhone and won’t reach your other devices.",
                        tableName: "Settings", comment: "Settings: the note when iCloud is off, on an iPhone.")
        case (.off, true):
            return Text("iCloud is off, so your settings and history stay on this iPad and won’t reach your other devices.",
                        tableName: "Settings", comment: "Settings: the note when iCloud is off, on an iPad.")
        case (.full, _):
            return Text("Your iCloud storage is full, so changes here won’t reach your other devices.",
                        tableName: "Settings", comment: "Settings: the note when the user's iCloud storage is full.")
        case (.paused, false):
            return Text("iCloud sync is paused, so your settings and history stay on this iPhone and won’t reach your other devices.",
                        tableName: "Settings",
                        comment: "Settings: the note after the user deleted Shipped's data from iCloud, on an iPhone.")
        case (.paused, true):
            return Text("iCloud sync is paused, so your settings and history stay on this iPad and won’t reach your other devices.",
                        tableName: "Settings",
                        comment: "Settings: the note after the user deleted Shipped's data from iCloud, on an iPad.")
        case (.switchedAccount, false):
            return Text("You’ve switched iCloud accounts, so Shipped has stopped syncing. Your settings and history are still on this iPhone.",
                        tableName: "Settings",
                        comment: "Settings: the note after the user switched iCloud accounts, on an iPhone.")
        case (.switchedAccount, true):
            return Text("You’ve switched iCloud accounts, so Shipped has stopped syncing. Your settings and history are still on this iPad.",
                        tableName: "Settings",
                        comment: "Settings: the note after the user switched iCloud accounts, on an iPad.")
        }
    }

    private var button: Text {
        switch note {
        case .off:
            return Text("Turn on iCloud", tableName: "Settings",
                        comment: "Settings: under the iCloud off note, the button that opens iOS Settings.")
        case .full:
            return Text("Open Settings", tableName: "Settings",
                        comment: "Settings: under the iCloud full note, the button that opens iOS Settings.")
        case .paused:
            return Text("Sync again", tableName: "Settings",
                        comment: "Settings: under the iCloud paused note, the button that turns iCloud sync back on.")
        case .switchedAccount:
            return Text("Sync with this account", tableName: "Settings",
                        comment: "Settings: under the switched iCloud accounts note, the button that asks before syncing with the new account.")
        }
    }

    private var mergeQuestion: Text {
        isPad
            ? Text("Add this iPad’s Shipped history to the iCloud account you’re using now?", tableName: "Settings",
                   comment: "Settings, asking after the user switched iCloud accounts, on an iPad: the question.")
            : Text("Add this iPhone’s Shipped history to the iCloud account you’re using now?", tableName: "Settings",
                   comment: "Settings, asking after the user switched iCloud accounts, on an iPhone: the question.")
    }
}
