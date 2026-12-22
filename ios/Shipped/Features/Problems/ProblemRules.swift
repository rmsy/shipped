// ProblemRules.swift
// The pure decisions behind the problem screens and cards, tested in
// ShippedTests/Problems/.
import Foundation
import SharedKit

/// What the screen does with a connect step's outcome.
enum ConnectResult: Equatable {
    /// Linked and working: back to Today. The problem goes by itself.
    case fixed
    /// The user closed GitHub's page: nothing to say.
    case unchanged
    /// Reconnecting found no installation of the App: offer Connect GitHub,
    /// which installs it.
    case appMissing
    /// Didn't work: say why under the message (`ConnectFailureText`), and
    /// the same button tries again.
    case failed(GitHubConnect.Outcome)

    init(_ outcome: GitHubConnect.Outcome, reconnecting: Bool) {
        switch outcome {
        case .connected, .alreadyLinked: self = .fixed
        case .cancelled: self = .unchanged
        case .appNotInstalled: self = reconnecting ? .appMissing : .failed(outcome)
        case .failed: self = .failed(outcome)
        }
    }
}

/// Keeping the saved Screen Time access in step with iOS, on open and on
/// return to the foreground.
enum ScreenTimeAccess {
    /// The value to save, or `nil` when nothing changes: only once setup
    /// finished on this device (onboarding asks for itself), and only when
    /// iOS says otherwise than what was saved.
    static func change(saved: Bool?, systemAllows: Bool, setupFinished: Bool) -> Bool? {
        guard setupFinished, let saved, saved != systemAllows else { return nil }
        return systemAllows
    }
}
