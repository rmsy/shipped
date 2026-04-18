// GitHubClient.swift
import Foundation

public struct GitHubUser: Codable, Sendable, Equatable {
    public let login: String
    public let id: Int
    public let name: String?
}

public enum GitHubClientError: Error, Equatable {
    case unauthorized
    case rateLimited(retryAfter: TimeInterval?)
    case http(status: Int, body: String?)
    case decoding(String)
    case invalidURL
}

/// Minimal async client over the REST v3 endpoints we actually need.
public actor GitHubClient {
    public static let defaultBaseURL = URL(string: "https://api.github.com")!

    private let baseURL: URL
    private let session: URLSession
    private let tokenProvider: @Sendable () async throws -> String?
    private let onUnauthorized: (@Sendable () async throws -> String?)?

    public init(baseURL: URL = GitHubClient.defaultBaseURL,
                session: URLSession = .shared,
                tokenProvider: @escaping @Sendable () async throws -> String?,
                onUnauthorized: (@Sendable () async throws -> String?)? = nil) {
        self.baseURL = baseURL
        self.session = session
        self.tokenProvider = tokenProvider
        self.onUnauthorized = onUnauthorized
    }

    public func fetchUser() async throws -> GitHubUser {
        try await getJSON(path: "/user")
    }

    /// Returns the numeric installation ids of the GitHub App installations
    /// the authenticated user can access. Used at sign-in time to tell the
    /// Worker which webhook deliveries should fan out to this device.
    public func fetchInstallationIds() async throws -> [Int] {
        let response: InstallationsResponse = try await getJSON(path: "/user/installations?per_page=100")
        return response.installations.map(\.id)
    }

    /// Returns counts since `since` (the user's most-recent reset-time
    /// boundary). Uses GitHub's search API — `search/commits` for commits
    /// (works for both public and private repos the user can read) and
    /// `search/issues` for PRs/issues.
    public func fetchTodayCounts(login: String,
                                 filter: Filter,
                                 since: Date,
                                 timezone: TimeZone = .current) async throws -> DailyProgress {
        let sinceISO = Self.iso8601(since)

        async let commitItems: CommitSearchResponse = getJSON(
            path: "/search/commits?per_page=100&q="
                + Self.queryParameter("author:\(login) committer-date:>=\(sinceISO)")
        )
        async let prItems: SearchResponse = getJSON(
            path: "/search/issues?q="
                + Self.queryParameter("type:pr author:\(login) closed:>=\(sinceISO)")
        )
        async let issueItems: SearchResponse = getJSON(
            path: "/search/issues?q="
                + Self.queryParameter("type:issue author:\(login) closed:>=\(sinceISO)")
        )

        let commitList = try await commitItems
        let prList = try await prItems
        let issueList = try await issueItems

        let commits = commitList.items
            .filter { commitItemAllowed($0, filter: filter) }
            .count
        let prsClosed = prList.items.filter { itemAllowed($0, filter: filter) }.count
        let issuesClosed = issueList.items.filter { itemAllowed($0, filter: filter) }.count

        return DailyProgress(date: since,
                             commits: commits,
                             prsClosed: prsClosed,
                             issuesClosed: issuesClosed,
                             unlockedAt: nil)
    }

    /// Computes the most recent reset-time boundary at-or-before `now`. If
    /// `now` is at or past today's reset instant, returns today's; otherwise
    /// yesterday's.
    public static func mostRecentResetBoundary(now: Date,
                                               resetMinutesPastMidnight: Int,
                                               timezone: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timezone
        let startOfToday = cal.startOfDay(for: now)
        let todayReset = cal.date(byAdding: .minute,
                                  value: resetMinutesPastMidnight,
                                  to: startOfToday) ?? startOfToday
        if now >= todayReset {
            return todayReset
        }
        return cal.date(byAdding: .day, value: -1, to: todayReset) ?? todayReset
    }

    // MARK: - Internals

    private func itemAllowed(_ item: SearchIssueItem, filter: Filter) -> Bool {
        guard let url = URL(string: item.repositoryUrl) else { return false }
        // repository_url looks like "https://api.github.com/repos/owner/name"
        let parts = url.pathComponents.drop(while: { $0 != "repos" }).dropFirst()
        guard parts.count >= 2 else { return false }
        let org = String(parts.first!)
        let name = String(parts[parts.index(after: parts.startIndex)])
        let repo = "\(org)/\(name)"
        return FilterEvaluator.isAllowed(filter: filter, org: org, repo: repo)
    }

    private func commitItemAllowed(_ item: CommitSearchResponse.Item, filter: Filter) -> Bool {
        guard let full = item.repository?.fullName else { return false }
        let parts = full.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2 else { return false }
        return FilterEvaluator.isAllowed(filter: filter, org: String(parts[0]), repo: full)
    }

    private func getJSON<T: Decodable>(path: String) async throws -> T {
        let initialToken = try await tokenProvider()
        do {
            return try await performGet(path: path, token: initialToken)
        } catch GitHubClientError.unauthorized {
            guard let onUnauthorized else { throw GitHubClientError.unauthorized }
            let refreshed = try await onUnauthorized()
            guard let refreshed, !refreshed.isEmpty else {
                throw GitHubClientError.unauthorized
            }
            return try await performGet(path: path, token: refreshed)
        }
    }

    private func performGet<T: Decodable>(path: String, token: String?) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw GitHubClientError.invalidURL
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("Shipped/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw GitHubClientError.http(status: -1, body: nil)
        }
        switch http.statusCode {
        case 200..<300:
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                return try decoder.decode(T.self, from: data)
            } catch {
                throw GitHubClientError.decoding(String(describing: error))
            }
        case 401, 403:
            // 403 with X-RateLimit-Remaining:0 means rate-limit, not auth.
            if http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
                let reset = http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init)
                let retryAfter = reset.map { $0 - Date().timeIntervalSince1970 }
                throw GitHubClientError.rateLimited(retryAfter: retryAfter)
            }
            throw GitHubClientError.unauthorized
        case 429:
            let ra = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            throw GitHubClientError.rateLimited(retryAfter: ra)
        default:
            throw GitHubClientError.http(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }
    }

    // MARK: - Utilities

    static func startOfLocalDay(_ date: Date, in tz: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.startOfDay(for: date)
    }

    static func yyyyMMdd(_ date: Date, timezone: TimeZone) -> String {
        let f = DateFormatter()
        f.timeZone = timezone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// ISO 8601 in the device's local timezone, e.g. `2026-04-18T04:00:00-07:00`.
    /// GitHub's `search/commits` and `search/issues` accept this form in the
    /// `committer-date:>=` / `closed:>=` qualifiers.
    static func iso8601(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    static func queryParameter(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw
    }

    // MARK: - REST payload shapes

    private struct EventItem: Decodable {
        let type: String
        let createdAt: Date
        let repo: Repo?
        let payload: Payload?
        struct Repo: Decodable { let name: String }
        struct Payload: Decodable {
            let size: Int?
            let commits: [Commit]?
            struct Commit: Decodable {
                let author: Author?
                struct Author: Decodable { let email: String?; let name: String? }
            }
        }
    }

    private struct InstallationsResponse: Decodable {
        let installations: [Installation]
        struct Installation: Decodable { let id: Int }
    }

    /// Wire shape for `/search/commits` — we only need repo identity.
    struct CommitSearchResponse: Decodable {
        let items: [Item]
        struct Item: Decodable {
            let repository: Repo?
            struct Repo: Decodable { let fullName: String? }
        }
    }

    private struct SearchResponse: Decodable {
        let items: [SearchIssueItem]
    }

    private struct SearchIssueItem: Decodable {
        // Named `repositoryUrl` (not `repositoryURL`) because the decoder uses
        // .convertFromSnakeCase, which turns "repository_url" into "repositoryUrl".
        let repositoryUrl: String
    }
}
