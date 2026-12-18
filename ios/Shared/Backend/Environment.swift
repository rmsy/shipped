// Environment.swift
import Foundation

/// Which Worker and GitHub App a build talks to. Debug builds (from Xcode)
/// are to use staging, Release builds (TestFlight and the App Store)
/// production, so a build in development never reaches real users' data.
/// Until `debugBuildsUseStaging` is on, every build uses production. The
/// Worker's half is `[env.staging]` in `worker/wrangler.toml`;
/// `worker/README.md`, "Environments", has both.
///
/// Not named `Environment`, which would hide SwiftUI's in every file that
/// imports both.
public enum BackendEnvironment: String, CaseIterable, Sendable {
    case production
    case staging

    /// This build's.
    public static let current = forBuild(debug: isDebugBuild)

    /// Whether Debug builds talk to staging yet. Off until staging keeps its
    /// own keychain items and registration: a Debug build shares the
    /// keychain, and iCloud Keychain, with TestFlight and App Store builds,
    /// so a staging link key would replace production's on every device.
    public static let debugBuildsUseStaging = false

    /// Staging for a Debug build (once `debugBuildsUseStaging` is on),
    /// production for a Release build.
    public static func forBuild(debug: Bool, stagingOn: Bool = debugBuildsUseStaging) -> BackendEnvironment {
        debug && stagingOn ? .staging : .production
    }

    /// Where the Worker answers.
    public var workerURL: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = workerHost
        return components.url ?? URL(fileURLWithPath: "/")
    }

    /// The GitHub App that connecting GitHub installs and signs in with. Its
    /// webhook goes to this environment's Worker, which holds its secrets.
    public var gitHubApp: GitHubAppIdentity {
        switch self {
        case .production:
            GitHubAppIdentity(slug: "shipped-earn-your-scroll", clientID: "Iv23liGtPWzDQTOgokpo")
        case .staging:
            // "Shipped Staging": Isaac creates it (worker/README.md,
            // "Setting up staging") and pastes its slug and client ID here.
            GitHubAppIdentity(slug: "PASTE-STAGING-APP-SLUG", clientID: "PASTE-STAGING-GITHUB-CLIENT-ID")
        }
    }

    private var workerHost: String {
        switch self {
        case .production: "shipped.rmsy.workers.dev"
        case .staging: "shipped-staging.rmsy.workers.dev"
        }
    }
}

/// A GitHub App, as the app names it. Both values are public: they are in
/// the URLs the user sees.
public struct GitHubAppIdentity: Equatable, Sendable {
    /// The App's name in `github.com/apps/<slug>`.
    public let slug: String
    /// The App's OAuth client ID. The Worker holds the secret.
    public let clientID: String
}

#if DEBUG
private let isDebugBuild = true
#else
private let isDebugBuild = false
#endif
