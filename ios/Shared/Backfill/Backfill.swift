// Backfill.swift
import Foundation

/// What `GapFill` and `RepoList` remember between runs on this device. It
/// never syncs: the holes are this device's own, and so is GitHub's
/// "rate limited" answer to its token.
public struct BackfillState: Codable, Equatable, Sendable {
    /// A stretch of time the Worker's log could no longer send.
    public struct Gap: Codable, Equatable, Sendable {
        public var start: Date
        public var end: Date
        /// The account and repo pairs already read (`key(_:_:)`).
        public var done: [String] = []

        public init(start: Date, end: Date, done: [String] = []) {
            self.start = start
            self.end = end
            self.done = done
        }

        static func key(_ account: GitHubUserID, _ repo: String) -> String {
            "\(account)/\(repo.lowercased())"
        }
    }

    /// The log's `asOf` when gap filling last looked.
    public var heardFrom: Date?
    /// Holes not filled yet, oldest first.
    public var gaps: [Gap] = []
    /// GitHub said to wait until then.
    public var rateLimitedUntil: Date?

    public init() {}
}

/// The app's way in to `Baseline`, `GapFill` and `RepoList`, with this
/// device's GitHub tokens, the Worker client the app set (`Ingest.client`,
/// which renews them) and `BackfillState` kept in the app's defaults. Only
/// the app runs these: extensions hold no GitHub token.
public enum Backfill {
    static let stateKey = "backfill.state"
    /// Whether a daily run is under way in this process.
    private static let running = Locked(false)

    /// About daily, and when the app opens: reads the repo list if it's a
    /// day old and fills any hole the log couldn't. Quiet; a second call
    /// while one runs does nothing.
    public static func runDaily(defaults: UserDefaults = .standard) async {
        guard let access = access(), let store = try? Ingest.openStore() else { return }
        guard running.withLock({ busy in
            defer { busy = true }
            return !busy
        }) else { return }
        defer { running.withLock { $0 = false } }

        var state = load(defaults)
        _ = try? await RepoList.refresh(force: false, state: &state, access: access, store: store, now: Date())
        _ = try? await GapFill.run(state: &state, access: access, store: store, now: Date(), timeZone: .current)
        // Keep a wait the filter screens' read heard meanwhile.
        state.rateLimitedUntil = [state.rateLimitedUntil, load(defaults).rateLimitedUntil].compactMap { $0 }.max()
        save(state, to: defaults)
    }

    /// Reads the repo list now, for the filter screens as they open.
    public static func refreshRepoList(defaults: UserDefaults = .standard) async -> RepoList.Outcome {
        guard let access = access(), let store = try? Ingest.openStore() else { return .failed }
        var state = load(defaults)
        let before = state.rateLimitedUntil
        let outcome = (try? await RepoList.refresh(force: true, state: &state, access: access, store: store,
                                                   now: Date())) ?? .failed
        if state.rateLimitedUntil != before {
            // Only the wait: a daily run may be changing the holes.
            var latest = load(defaults)
            latest.rateLimitedUntil = state.rateLimitedUntil
            save(latest, to: defaults)
        }
        return outcome
    }

    /// The linked accounts this device holds no token for, so can't
    /// update the repo list: the Repos screen offers to reauthorize them.
    public static func repoListNeedsToken() -> [GitHubUserID] {
        guard let access = access(), let settings = try? Ingest.openStore().read(.settings) else { return [] }
        return RepoList.needsToken(access: access, settings: settings)
    }

    /// The last 28 days from GitHub, for the goal step: `nil` after
    /// `Baseline.timeLimit` or when GitHub can't be read.
    public static func baseline(timeZone: TimeZone = .current) async -> Baseline.Days? {
        guard let access = access(), let settings = try? Ingest.openStore().read(.settings) else { return nil }
        return await Baseline.read(access: access, settings: settings, now: Date(), timeZone: timeZone)
    }

    private static func access() -> GitHubAccess? {
        Ingest.client.map { GitHubAccess(client: $0) }
    }

    static func load(_ defaults: UserDefaults) -> BackfillState {
        defaults.data(forKey: stateKey).flatMap { try? JSONDecoder().decode(BackfillState.self, from: $0) }
            ?? BackfillState()
    }

    static func save(_ state: BackfillState, to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: stateKey) }
    }
}
