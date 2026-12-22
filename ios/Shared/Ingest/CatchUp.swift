// CatchUp.swift
import Foundation

/// Catches up from the Worker's 7-day log, with this device's link keys, and
/// adds what it missed the same way a push does (`Arrival`). It only ever
/// adds. One request, with nothing an extension can't link, so the shield's
/// button can run it (#100).
///
/// Runs when the app opens or returns to the foreground, from background
/// refresh about hourly, and when a push says to (`more`, or a payload this
/// app can't read). When it adds something it decides the lock before
/// anything else waits on the network; callers decide it again after, which
/// also covers a catch-up that couldn't run.
public enum CatchUp {
    /// A catch-up within this long of the last one is skipped, unless forced.
    static let minimumInterval: TimeInterval = 60

    public enum Outcome: Equatable, Sendable {
        /// Something was added: commits, or an account's state.
        case added
        case nothingNew
        /// The last catch-up was under a minute ago.
        case skipped
        /// No answer from the Worker. Nothing changed.
        case offline
        /// No Worker client in this process, or no linked account with a
        /// link key on this device: nothing to ask for.
        case notAsked
    }

    /// Catches up with this process's client and link keys, decides the
    /// lock if that added something, then tells the Worker this device's
    /// state if it changed. `force` skips the once-a-minute limit, for a
    /// push that says commits were left out.
    @discardableResult
    public static func run(force: Bool = false) async throws -> Outcome {
        guard let client = Ingest.client else { return .notAsked }
        let store = try Ingest.openStore()
        let outcome = try await run(force: force, store: store, keys: Ingest.linkKeys, now: Date(),
                                    timeZone: .current, log: client.log)
        if outcome == .added {
            // Commits arrived, as by a push.
            _ = try? LockEnforcer.run(.push, store: store)
        }
        if outcome != .offline {
            await DeviceStateReport.sendIfChanged(store: store)
        }
        return outcome
    }

    static func run(force: Bool, store: SharedStore, keys: () throws -> [GitHubUserID: LinkKey], now: Date,
                    timeZone: TimeZone,
                    log: (Date?, [LinkKey]) async throws -> LogResponse) async throws -> Outcome {
        let markers = try store.read(.deviceMarkers)
        if !force, let last = markers.lastCatchUpAt, last <= now, now.timeIntervalSince(last) < minimumInterval {
            return .skipped
        }
        let settings = try store.read(.settings)
        let presented = Ingest.presented(settings, keys: try keys())
        guard !presented.isEmpty else { return .notAsked }

        let accounts = presented.map(\.account)
        let contents: Arrival.Contents
        do {
            let answer = try await log(since(markers.logAsOf, settings: settings, presented: accounts),
                                       presented.map(\.key))
            let valid = Set(answer.accounts.map(\.id))
            let refused = accounts.filter { !valid.contains($0) }
            // A refused account's rows weren't in this answer: keep asking
            // from where it was, so they come back once its key works.
            contents = Arrival.Contents(commits: answer.commits, accounts: answer.accounts, refused: refused,
                                        isCatchUp: true, logAsOf: refused.isEmpty ? answer.asOf : markers.logAsOf,
                                        fromWorker: true)
        } catch WorkerError.unreachable {
            return .offline
        } catch WorkerError.worker(let body, _) where body.code == .badLinkKey || body.code == .needsReconnect {
            // Every key presented was refused.
            contents = Arrival.Contents(refused: accounts, isCatchUp: true, logAsOf: markers.logAsOf)
        }
        return try Arrival.take(contents, store: store, now: now, timeZone: timeZone) ? .added : .nothingNew
    }

    /// How far the device's clock, which stamps `linkedAt`, may be behind
    /// the Worker's, which stamps `asOf`.
    static let clockAllowance: TimeInterval = 60 * 60

    /// Where to ask from: the last answer's `asOf`, so rows written or
    /// changed since (a commit landing, a weight rising) come back too. All
    /// 7 days instead when there was no answer yet, or when an account
    /// linked around or after then, whose older rows that `asOf` would leave
    /// out.
    static func since(_ logAsOf: Date?, settings: UserSettings, presented: [GitHubUserID]) -> Date? {
        guard let logAsOf else { return nil }
        let linkedSince = settings.accounts.contains {
            presented.contains($0.id) && $0.linkedAt >= logAsOf.addingTimeInterval(-clockAllowance)
        }
        return linkedSince ? nil : logAsOf
    }
}
