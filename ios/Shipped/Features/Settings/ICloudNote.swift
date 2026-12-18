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

    /// The note for iCloud sync's status, or `nil` when there is nothing to
    /// say: it syncs, it hasn't checked yet, iCloud is out of reach for a
    /// moment (sync starts again by itself), or a different iCloud account
    /// is signed in, which the second-device flow asks about (#106).
    init?(_ status: CloudSyncStatus) {
        switch status {
        case .signedOut, .restricted: self = .off
        case .full: self = .full
        case .deletedInICloud: self = .paused
        case .starting, .on, .unavailable, .differentAccount: return nil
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
/// Settings, where iCloud is turned on or storage is freed, or, once the
/// user deleted Shipped's data from iCloud, one that syncs again.
struct ICloudNoteView: View {
    let note: ICloudNote

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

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
    }

    private var buttonID: String {
        switch note {
        case .off, .full: "settings.iCloud.open"
        case .paused: "settings.iCloud.resume"
        }
    }

    private func act() {
        switch note {
        case .off, .full:
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        case .paused:
            Task { await model.resumeICloudSync() }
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
        }
    }
}
