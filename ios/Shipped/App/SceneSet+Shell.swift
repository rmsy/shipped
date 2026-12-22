// SceneSet+Shell.swift
// Debug builds only. The app shell's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let shell = SceneSet(scenes: [
        // Broken on purpose: a button with no label, so the accessibility
        // audit's own test sees the audit fail. Exempt in AuditExemptions.
        SceneEntry("auditSelfTest", ticket: 193, fixtures: [.threeOfFive]) {
            Button {} label: { Rectangle().fill(.textPrimary).frame(width: 44, height: 44) }
                .accessibilityIdentifier("audit.unlabelled")
        },
    ])
}
#endif
