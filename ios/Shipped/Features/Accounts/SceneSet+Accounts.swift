// SceneSet+Accounts.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let accounts = SceneSet(scenes: [
        SceneEntry("accounts", ticket: 104, fixtures: [.twoAccounts, .reconnectGitHub]) { AccountsScreen() },
    ])
}
#endif
