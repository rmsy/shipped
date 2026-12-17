// ICloudNote.swift
import SwiftUI
import UIKit

/// Why this device isn't syncing through iCloud, for the quiet note at the
/// bottom of Settings (the "iCloud off" board).
enum ICloudNote: Equatable, Sendable {
    /// No iCloud account, or iCloud is off for Shipped.
    case off
    /// The user's iCloud storage is full.
    case full
}

extension EnvironmentValues {
    /// The note Settings shows, or `nil` while iCloud syncs. Nothing sets
    /// it until iCloud sync (#105) reports its status; the scene launcher
    /// sets it to show the note.
    @Entry var settingsICloudNote: ICloudNote? = nil
}

/// The note: a line saying what isn't syncing, and a button to iOS
/// Settings, where iCloud is turned on or storage is freed.
struct ICloudNoteView: View {
    let note: ICloudNote

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            message
                .shippedFont(.message)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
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
            .accessibilityIdentifier("settings.iCloud.open")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .testMarker("settings.iCloud")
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
        }
    }
}
