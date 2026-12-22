// SceneSet+Problems.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let problems = SceneSet(scenes: [
        SceneEntry("reconnectGitHub", ticket: 123, fixtures: [.reconnectGitHub]) {
            ProblemScreen(problem: .reconnectGitHub)
        },
        SceneEntry("gitHubNotConnected", ticket: 123, fixtures: [.gitHubNotConnected]) {
            ProblemScreen(problem: .gitHubNotConnected)
        },
        SceneEntry("screenTimeOff", ticket: 123, fixtures: [.screenTimeOff]) {
            ProblemScreen(problem: .screenTimeOff)
        },
    ], alsoOn: [
        "today": [.appsUnreadable, .registrationFailing],
    ])
}
#endif
