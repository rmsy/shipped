// SceneSet+Help.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let help = SceneSet(scenes: [
        // Mail is off in Help's scenes, so "Send feedback" opens the copy
        // page on every simulator.
        SceneEntry("help", ticket: 67, fixtures: [.threeOfFive]) {
            HelpScreen(canSendMail: { false })
        },
        SceneEntry("helpTranslation", ticket: 67, fixtures: [.threeOfFive]) {
            HelpScreen(canSendMail: { false }, context: .german)
        },
        SceneEntry("helpCopy", ticket: 67, fixtures: [.threeOfFive, .twoAccounts]) { HelpCopyScene() },
    ])
}
#endif
