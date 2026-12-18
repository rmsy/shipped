// ProblemRules.swift
// The pure decisions behind the problem screens and cards, tested in
// ShippedTests/Problems/.
import Foundation
import SharedKit

/// What the problem screen shows: the problem, or GitHub's connect page in
/// its place when reconnecting found the App installed nowhere.
enum ProblemPage: Equatable {
    case reconnectGitHub
    case connectGitHub
    case screenTimeOff

    init(_ problem: Problem, appMissing: Bool) {
        switch problem {
        case .screenTimeOff: self = .screenTimeOff
        case .gitHubNotConnected: self = .connectGitHub
        case .reconnectGitHub: self = appMissing ? .connectGitHub : .reconnectGitHub
        }
    }
}

/// What the screen does with a connect step's outcome.
enum ConnectResult: Equatable {
    /// Linked and working: back to Today. The problem goes by itself.
    case fixed
    /// The user closed GitHub's page: nothing to say.
    case unchanged
    /// Reconnecting found no installation of the App: offer Connect GitHub,
    /// which installs it.
    case appMissing
    /// Didn't work: say why under the message, and the same button tries
    /// again.
    case failed(ConnectFailure)

    init(_ outcome: GitHubConnect.Outcome, reconnecting: Bool) {
        switch outcome {
        case .connected, .alreadyLinked: self = .fixed
        case .cancelled: self = .unchanged
        case .appNotInstalled: self = reconnecting ? .appMissing : .failed(.noRepos)
        case .failed(let failure): self = .failed(ConnectFailure(failure))
        }
    }
}

/// Why connecting didn't work, as the screen says it.
enum ConnectFailure: Equatable {
    case offline
    /// GitHub refused the sign-in, or it came back wrong.
    case signIn
    /// Signed in as another account than the one to reconnect.
    case otherAccount
    case tryLater
    /// The App was installed on no account with repos picked.
    case noRepos
    /// Anything else: the server, a save that failed, an account removed
    /// meanwhile.
    case other

    init(_ failure: GitHubConnect.Failure) {
        switch failure {
        case .offline: self = .offline
        case .gitHubRefused, .signInFailed: self = .signIn
        case .otherAccount: self = .otherAccount
        case .tryLater: self = .tryLater
        case .server, .notSaved, .notLinked: self = .other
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

/// The registration card's rule.
enum RegistrationCard {
    /// Failures in a row before the card shows: with the retries' backoff
    /// (30 seconds, then 1 and 2 minutes), about three and a half minutes
    /// of trying.
    static let repeatedFailures = 3

    static func shows(failures: Int) -> Bool {
        failures >= repeatedFailures
    }
}

/// The picked-apps card's rule: the lock last found this device's picks
/// unreadable, as on a phone restored from a backup.
enum AppsUnreadableCard {
    static func shows(_ markers: DeviceMarkers) -> Bool {
        markers.lastLock?.reason == .appsUnreadable
    }
}
