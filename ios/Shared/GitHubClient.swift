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

    /// Returns counts derived from the user's public events + closed-issue
    /// search endpoint, scoped to "today" in `timezone`.
    public func fetchTodayCounts(login: String,
                                 filter: Filter,
                                 timezone: TimeZone = .current,
                                 now: Date = Date()) async throws -> DailyProgress {
        let dayStart = Self.startOfLocalDay(now, in: timezone)
        async let events: [EventItem] = getJSON(path: "/users/\(login)/events?per_page=100")
        async let prItems: SearchResponse = getJSON(
            path: "/search/issues?q=" + Self.queryParameter("type:pr+author:\(login)+closed:>=\(Self.yyyyMMdd(dayStart, timezone: timezone))")
        )
        async let issueItems: SearchResponse = getJSON(
            path: "/search/issues?q=" + Self.queryParameter("type:issue+author:\(login)+closed:>=\(Self.yyyyMMdd(dayStart, timezone: timezone))")
        )

        let eventList = try await events
        let prList = try await prItems
        let issueList = try await issueItems

        var commits = 0
        for e in eventList where e.type == "PushEvent" && e.createdAt >= dayStart {
            guard let repo = e.repo?.name,
                  let org = repo.split(separator: "/").first.map(String.init) else { continue }
            guard FilterEvaluator.isAllowed(filter: filter, org: org, repo: repo) else { continue }
            // Only count commits authored by this user.
            let own = e.payload?.commits?.filter { ($0.author?.email ?? "").lowercased().contains(login.lowercased()) || ($0.author?.name ?? "").lowercased() == login.lowercased() } ?? []
            commits += own.isEmpty ? (e.payload?.size ?? 0) : own.count
        }

        let prsClosed = prList.items.filter { itemAllowed($0, filter: filter) }.count
        let issuesClosed = issueList.items.filter { itemAllowed($0, filter: filter) }.count

        return DailyProgress(date: dayStart,
                             commits: commits,
                             prsClosed: prsClosed,
                             issuesClosed: issuesClosed,
                             unlockedAt: nil)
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

    private struct SearchResponse: Decodable {
        let items: [SearchIssueItem]
    }

    private struct SearchIssueItem: Decodable {
        // Named `repositoryUrl` (not `repositoryURL`) because the decoder uses
        // .convertFromSnakeCase, which turns "repository_url" into "repositoryUrl".
        let repositoryUrl: String
    }
}
