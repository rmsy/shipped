// Baseline.swift
import Foundation

/// The user's commits per day over the 28 days before today, read from
/// GitHub right after they connect it, for the goal step (#110) to show
/// behind its slider. For that step only: nothing here is written to the
/// store, so streaks and history still count from install.
///
/// Counts each commit once, on the day it was committed (by the day end
/// and time zone passed in), among the commits on the default branches of
/// the repos the App reaches that a linked account with a token here
/// authored. Gives up after `timeLimit`, or when GitHub can't be read: the
/// goal step works without it.
public enum Baseline {
    /// How many days it covers, ending yesterday.
    public static let length = Stats.baselineDays
    /// How long the goal step waits for it.
    public static let timeLimit: TimeInterval = 5
    /// The most recently pushed repos it reads, at most.
    static let maxRepos = 30
    /// The most requests one read makes for each account.
    static let maxRequests = 60
    /// How many repos it reads at once.
    static let parallel = 6

    public struct DayCount: Equatable, Sendable {
        public var day: DayKey
        public var commits: Int

        public init(day: DayKey, commits: Int) {
            self.day = day
            self.commits = commits
        }
    }

    public struct Days: Equatable, Sendable {
        /// Every one of the `length` days before today, oldest first; a day
        /// with no commits counts 0.
        public var days: [DayCount]

        public var total: Int { days.reduce(0) { $0 + $1.commits } }
        public var perDay: Double { days.isEmpty ? 0 : Double(total) / Double(days.count) }
    }

    /// The 28 days before the day containing `now`, by `settings`' day end
    /// in `timeZone`. `nil` when no linked account has a token here, GitHub
    /// refused or didn't answer, or `timeLimit` passed first.
    static func read(access: GitHubAccess, settings: UserSettings, now: Date, timeZone: TimeZone,
                     timeLimit: TimeInterval = timeLimit) async -> Days? {
        let accounts = access.accounts(in: settings).held
        guard !accounts.isEmpty, let window = try? window(before: now, dayEnd: settings.dayEnd.value,
                                                          timeZone: timeZone) else { return nil }
        let found = await within(timeLimit) {
            try await commitTimes(accounts, access: access, since: window.start, until: window.end)
        }
        guard let found else { return nil }
        return try? days(found, window: window, dayEnd: settings.dayEnd.value, timeZone: timeZone)
    }

    /// From the start of the first day to the start of today.
    static func window(before now: Date, dayEnd: DayEnd,
                       timeZone: TimeZone) throws -> (first: DayKey, start: Date, end: Date) {
        let today = try DayBoundary.day(containing: now, dayEnd: dayEnd, timeZone: timeZone)
        guard let first = today.day.adding(days: -length) else { throw DayOutOfRange() }
        let start = try DayBoundary.interval(of: first, dayEnd: dayEnd, timeZone: timeZone).start
        return (first, start, today.start)
    }

    /// Each commit found, by SHA, with when it was committed.
    static func commitTimes(_ accounts: [LinkedAccount], access: GitHubAccess, since: Date,
                            until: Date) async throws -> [String: Date] {
        var times: [String: Date] = [:]
        for account in accounts {
            let history = access.history(requests: maxRequests)
            let token = try await access.token(for: account.id)
            let repos = try await history.reachable(token: token).repos
                .filter { ($0.pushedAt ?? .distantFuture) >= since }
                .sorted { ($0.pushedAt ?? .distantFuture) > ($1.pushedAt ?? .distantFuture) }
                .prefix(maxRepos)
            // A repo GitHub won't list (an empty one answers 409), or one past
            // the request budget, counts nothing; the rest still count.
            let read: @Sendable (GitHubHistory.Repo) async throws -> [GitHubHistory.Commit] = { repo in
                do {
                    return try await history.commits(in: repo.fullName, author: account.login, since: since,
                                                     until: until, token: token)
                } catch GitHubHistory.Failure.refused, GitHubHistory.Failure.unreadable,
                        GitHubHistory.Failure.outOfRequests {
                    return []
                }
            }
            // At most `parallel` at once, the next starting as each ends.
            try await withThrowingTaskGroup(of: [GitHubHistory.Commit].self) { group in
                for repo in repos.prefix(parallel) { group.addTask { try await read(repo) } }
                var waiting = repos.dropFirst(parallel).makeIterator()
                while let commits = try await group.next() {
                    for commit in commits { times[commit.sha.lowercased()] = commit.committedAt }
                    if let repo = waiting.next() { group.addTask { try await read(repo) } }
                }
            }
        }
        return times
    }

    /// The commits counted into the window's days.
    static func days(_ times: [String: Date], window: (first: DayKey, start: Date, end: Date), dayEnd: DayEnd,
                     timeZone: TimeZone) throws -> Days {
        var counts: [DayKey: Int] = [:]
        for time in times.values where window.start <= time && time < window.end {
            counts[try DayBoundary.day(containing: time, dayEnd: dayEnd, timeZone: timeZone).day, default: 0] += 1
        }
        let days = (0..<length).compactMap { window.first.adding(days: $0) }
        return Days(days: days.map { DayCount(day: $0, commits: counts[$0] ?? 0) })
    }

    /// What `body` returns, or `nil` if it throws or `seconds` pass first,
    /// when it is cancelled.
    static func within<T: Sendable>(_ seconds: TimeInterval,
                                    _ body: @escaping @Sendable () async throws -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { try? await body() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
