// GapFill.swift
import Foundation

/// Fills the hole a phone leaves in its history when it doesn't hear from
/// the Worker for longer than the Worker's 7-day log reaches (off, or
/// offline, for more than a week): reads the missing commits from GitHub
/// and adds them the way a push does (`Arrival`), which only ever adds.
///
/// It notices a hole by the log's `asOf`: when the newest answer's `asOf`,
/// less 7 days, is later than the `asOf` it saw last, the log could no
/// longer send what was written in between. The hole is kept in
/// `BackfillState` until it is filled, so a run cut short (offline, rate
/// limited, out of requests, a token to renew) goes on next time, repo by
/// repo.
///
/// A day that already closed keeps its close: one closed as missed stays
/// missed. Gap filling completes history; it doesn't rewrite outcomes.
enum GapFill {
    /// How far back the Worker's log reaches.
    static let logReach: TimeInterval = 7 * 24 * 60 * 60
    /// Added on both sides of a hole, for the Worker's and the phone's
    /// clocks and the log's own overlap.
    static let margin: TimeInterval = 60 * 60
    /// A hole older than this is dropped unread, like the lock's own limit
    /// on closing days (`DayCloser.maxDays`).
    static let maxAge = TimeInterval(DayCloser.maxDays) * 24 * 60 * 60
    /// The most requests one run makes.
    static let maxRequests = 100

    enum Outcome: Equatable, Sendable {
        /// No hole to fill.
        case nothingToFill
        /// Commits were added.
        case added
        /// Every hole was read; GitHub had nothing the device lacked.
        case nothingNew
        /// No linked account has a token on this device. The hole is kept.
        case noToken
        /// A token expired or was revoked. Its account's part of the hole is
        /// kept, quietly; the other accounts were read.
        case tokenStopped
        /// GitHub asked to wait until then. Nothing runs before it.
        case rateLimited(until: Date)
        /// No answer. The hole is kept.
        case offline
        /// The run used its requests, or GitHub refused a listing; the rest
        /// is read next time.
        case unfinished
    }

    /// Records a hole if the log's latest `asOf` shows one since the last
    /// look, then remembers it.
    static func note(logAsOf: Date?, in state: inout BackfillState) {
        guard let logAsOf else { return }
        defer { state.heardFrom = max(state.heardFrom ?? logAsOf, logAsOf) }
        guard let heard = state.heardFrom else { return }
        let reach = logAsOf.addingTimeInterval(-logReach)
        guard reach > heard else { return }
        state.gaps.append(BackfillState.Gap(start: heard.addingTimeInterval(-margin),
                                            end: reach.addingTimeInterval(margin)))
    }

    /// Notes any new hole, then reads the holes from GitHub for each linked
    /// account with a token here, oldest hole first, and adds what the
    /// device lacks. Quiet: nothing is shown whatever happens. Throws only
    /// when the store can't be read or written.
    static func run(state: inout BackfillState, access: GitHubAccess, store: SharedStore, now: Date,
                    timeZone: TimeZone) async throws -> Outcome {
        note(logAsOf: try store.read(.deviceMarkers).logAsOf, in: &state)
        state.gaps.removeAll { $0.end < now.addingTimeInterval(-maxAge) }
        guard !state.gaps.isEmpty else { return .nothingToFill }
        if let until = state.rateLimitedUntil, until > now { return .rateLimited(until: until) }
        state.rateLimitedUntil = nil

        let settings = try store.read(.settings)
        let accounts = access.accounts(in: settings).held
        guard !accounts.isEmpty else { return .noToken }
        var reader = Reader(access: access, history: access.history(requests: maxRequests), store: store, now: now,
                            timeZone: timeZone,
                            known: try knownCommits(since: state.gaps.map(\.start).min() ?? now, store: store,
                                                    dayEnd: settings.dayEnd.value, now: now, timeZone: timeZone))
        // An account whose token stopped is left for this run; its holes
        // stay, and the other accounts are still read.
        var stopped = Set<GitHubUserID>()
        do {
            var index = 0
            while index < state.gaps.count {
                let gap = state.gaps[index]
                for account in accounts where !stopped.contains(account.id) {
                    do {
                        try await reader.fill(gap, for: account) { state.gaps[index].done.append($0) }
                    } catch GitHubHistory.Failure.tokenStopped {
                        stopped.insert(account.id)
                    }
                }
                if stopped.isEmpty {
                    state.gaps.remove(at: index)
                } else {
                    index += 1
                }
            }
        } catch GitHubHistory.Failure.rateLimited(let until) {
            state.rateLimitedUntil = until
            return .rateLimited(until: until)
        } catch GitHubHistory.Failure.unreachable {
            return .offline
        } catch is GitHubHistory.Failure {
            return .unfinished
        }
        if reader.added { return .added }
        return stopped.isEmpty ? .nothingNew : .tokenStopped
    }

    /// The commits the device has from the day before `start` to today,
    /// so one it took from the log or a push isn't added again with
    /// different times.
    static func knownCommits(since start: Date, store: SharedStore, dayEnd: DayEnd, now: Date,
                             timeZone: TimeZone) throws -> Set<CommitID> {
        guard let first = try DayBoundary.day(containing: start, dayEnd: dayEnd, timeZone: timeZone).day
            .adding(days: -1) else { return [] }
        let today = try DayBoundary.day(containing: now, dayEnd: dayEnd, timeZone: timeZone).day
        guard first <= today else { return [] }
        var known = Set<CommitID>()
        for day in try store.dayKeys() where first <= day && day <= today {
            do {
                known.formUnion(try store.read(.day(day)).commits.map(\.id))
            } catch SharedStoreError.newerFormat {
                // Written by a newer app: `Arrival` leaves it alone too.
            }
        }
        return known
    }

    /// One run's reads: tokens and repo lists are read once per account,
    /// and the commit IDs the device already has once per run.
    struct Reader {
        let access: GitHubAccess
        let history: GitHubHistory
        let store: SharedStore
        let now: Date
        let timeZone: TimeZone
        /// The commits the device has, with those this run added.
        var known: Set<CommitID>
        var tokens: [GitHubUserID: String] = [:]
        var repos: [GitHubUserID: [GitHubHistory.Repo]] = [:]
        var added = false

        /// Reads `gap` for `account`, repo by repo, adding what's missing
        /// and calling `done` with each repo it finished.
        mutating func fill(_ gap: BackfillState.Gap, for account: LinkedAccount,
                           done: (String) -> Void) async throws {
            // A commit counts only if its account was linked when it arrived.
            let start = max(gap.start, account.linkedAt)
            guard start < gap.end else { return }
            let token = try await token(for: account.id)
            for repo in try await reachable(account.id, token: token)
            where (repo.pushedAt ?? .distantFuture) >= start {
                let key = BackfillState.Gap.key(account.id, repo.fullName)
                guard !gap.done.contains(key) else { continue }
                let commits = try await missing(in: repo, by: account, from: start, to: gap.end, token: token)
                if !commits.isEmpty, try Arrival.take(Arrival.Contents(commits: commits), store: store, now: now,
                                                      timeZone: timeZone) {
                    added = true
                    known.formUnion(commits.map(\.id))
                }
                done(key)
            }
        }

        /// `repo`'s commits by `account` that arrived in the hole and that
        /// the device doesn't have, each at its push time where GitHub gives
        /// one and its commit time otherwise. A repo GitHub won't list (an
        /// empty one answers 409) has none.
        private func missing(in repo: GitHubHistory.Repo, by account: LinkedAccount, from start: Date, to end: Date,
                             token: String) async throws -> [WireCommit] {
            let commits: [GitHubHistory.Commit]
            do {
                commits = try await history.commits(in: repo.fullName, author: account.login, since: start,
                                                    until: end, token: token)
            } catch GitHubHistory.Failure.refused, GitHubHistory.Failure.unreadable {
                return []
            }
            let fresh = commits.compactMap { commit -> (id: CommitID, commit: GitHubHistory.Commit)? in
                guard let id = CommitID(sha: commit.sha), !known.contains(id) else { return nil }
                return (id, commit)
            }
            guard !fresh.isEmpty else { return [] }
            let pushed: [String: Date]
            do {
                pushed = try await history.pushTimes(in: repo.fullName, branch: repo.defaultBranch, since: start,
                                                     token: token)
            } catch GitHubHistory.Failure.refused, GitHubHistory.Failure.unreadable {
                pushed = [:]
            }
            return fresh.compactMap { id, commit in
                let time = pushed[commit.sha.lowercased()] ?? commit.committedAt
                // Later than the hole, it came or will come from the log.
                guard start <= time, time < end else { return nil }
                return WireCommit(id: id, repo: repo.fullName, branch: repo.defaultBranch,
                                  defaultBranch: repo.defaultBranch, receivedAt: time, landedAt: time,
                                  accounts: [account.id], coAuthors: [], message: firstLine(commit.message))
            }
        }

        private mutating func token(for account: GitHubUserID) async throws -> String {
            if let token = tokens[account] { return token }
            let token = try await access.token(for: account)
            tokens[account] = token
            return token
        }

        private mutating func reachable(_ account: GitHubUserID, token: String) async throws -> [GitHubHistory.Repo] {
            if let known = repos[account] { return known }
            let reached = try await history.reachable(token: token).repos
            repos[account] = reached
            return reached
        }
    }

    /// A commit message's first line as the contract carries it: at most
    /// 100 UTF-8 bytes, cut at a character, and left out when blank.
    static func firstLine(_ message: String) -> String? {
        let line = message.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !line.isEmpty else { return nil }
        var result = ""
        for character in line {
            guard result.utf8.count + String(character).utf8.count <= 100 else { break }
            result.append(character)
        }
        return result
    }
}
