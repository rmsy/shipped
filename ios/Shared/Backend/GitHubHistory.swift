// GitHubHistory.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The device's one GitHub REST client (#103, #404): the only place that
/// builds a request to GitHub's API and reads its answer. It reads with one
/// of this device's GitHub tokens: whose the token is, for connecting an
/// account; and the App's installations and the repos they reach, one repo's
/// commits by one author, and when commits were pushed to a branch, for
/// `Baseline`, `GapFill` and `RepoList` (in `Shared/Backfill/`).
///
/// It never renews a token: a 401 throws `tokenStopped`, and what to do
/// about it is the caller's (see "Tokens" in `Shared/Backfill/README.md`).
///
/// Every request is counted against the run's `RequestBudget`, so one run
/// asks GitHub a bounded number of times. A "rate limited" answer throws
/// `rateLimited` with the time GitHub said to wait until.
public struct GitHubHistory: Sendable {
    /// Sends a request and gives back the answer. `URLSession` outside tests.
    typealias Transport = WorkerClient.Transport

    /// How the app sends them.
    static let liveTransport: Transport = { try await URLSession.shared.data(for: $0) }

    static let baseURL = URL(string: "https://api.github.com")!

    /// How long one request waits for an answer.
    static let requestTimeout: TimeInterval = 15
    /// The most pages one listing reads.
    static let maxPages = 10
    /// How long to wait after a "slow down" answer that gives no time.
    static let defaultWait: TimeInterval = 60

    public enum Failure: Error, Equatable, Sendable {
        /// The token expired or was revoked (401), or couldn't be renewed.
        case tokenStopped
        /// GitHub asked us to wait until then.
        case rateLimited(until: Date)
        /// This run has made all the requests it may.
        case outOfRequests
        /// No answer.
        case unreachable
        /// Any other refusal, such as a repo the App can't read.
        case refused(status: Int)
        /// An answer we couldn't read.
        case unreadable
    }

    /// An App installation the token can reach, and who it belongs to.
    struct Installation: Equatable, Sendable {
        var id: Int
        var owner: RepoCatalog.Owner
    }

    /// A repo an installation reaches.
    struct Repo: Equatable, Sendable {
        /// "owner/name", as GitHub spells it.
        var fullName: String
        var isPrivate: Bool
        var defaultBranch: String
        /// The last push to any branch; `nil` when GitHub didn't say.
        var pushedAt: Date?
    }

    /// A commit on a repo's default branch.
    struct Commit: Equatable, Sendable {
        var sha: String
        /// The committer's date: when it was last made or rebased.
        var committedAt: Date
        var message: String
    }

    let transport: Transport
    let budget: RequestBudget
    let now: @Sendable () -> Date

    init(budget: RequestBudget, now: @escaping @Sendable () -> Date, transport: @escaping Transport) {
        self.transport = transport
        self.budget = budget
        self.now = now
    }

    // MARK: Calls

    /// The account `token` belongs to, asked of GitHub in one request, for
    /// the app's connect step.
    public static func signedInUser(token: String) async throws -> GitHubUserID {
        try await GitHubHistory(budget: RequestBudget(1), now: { Date() }, transport: liveTransport)
            .user(token: token)
    }

    /// The account `token` belongs to (`GET /user`).
    func user(token: String) async throws -> GitHubUserID {
        let (user, _): (User, _) = try await read(Self.baseURL.appendingPathComponent("/user"), token: token)
        return user.id
    }

    /// The App's installations the token can reach
    /// (`GET /user/installations`).
    func installations(token: String) async throws -> [Installation] {
        let read: [InstallationsPage] = try await pages("/user/installations", token: token)
        return read.flatMap(\.installations).map {
            Installation(id: $0.id, owner: RepoCatalog.Owner(login: $0.account.login,
                                                            isOrganization: $0.account.type == "Organization"))
        }
    }

    /// The repos `installation` reaches for this token's user
    /// (`GET /user/installations/{id}/repositories`).
    func repos(of installation: Int, token: String) async throws -> [Repo] {
        let read: [ReposPage] = try await pages("/user/installations/\(installation)/repositories", token: token)
        return read.flatMap(\.repositories).map {
            Repo(fullName: $0.fullName, isPrivate: $0.private, defaultBranch: $0.defaultBranch, pushedAt: $0.pushedAt)
        }
    }

    /// Everything the token reaches through the App: each installation's
    /// owner, and each repo once, whichever installation reaches it.
    func reachable(token: String) async throws -> (owners: [RepoCatalog.Owner], repos: [Repo]) {
        var owners: [RepoCatalog.Owner] = []
        var found: [Repo] = []
        var seen = Set<String>()
        for installation in try await installations(token: token) {
            owners.append(installation.owner)
            for repo in try await repos(of: installation.id, token: token)
            where seen.insert(repo.fullName.lowercased()).inserted {
                found.append(repo)
            }
        }
        return (owners, found)
    }

    /// The commits on `repo`'s default branch that `author` wrote, committed
    /// from `since` up to `until` (`GET /repos/{owner}/{repo}/commits`).
    /// GitHub matches the author by username and by the emails on the
    /// account; a commit the account only co-authored isn't among them.
    func commits(in repo: String, author: String, since: Date, until: Date,
                        token: String) async throws -> [Commit] {
        let query = [URLQueryItem(name: "author", value: author),
                     URLQueryItem(name: "since", value: Self.timestamp(since)),
                     URLQueryItem(name: "until", value: Self.timestamp(until))]
        let read: [[CommitItem]] = try await pages("/repos/\(repo)/commits", query: query, token: token)
        return read.flatMap { $0 }.map {
            Commit(sha: $0.sha, committedAt: $0.commit.committer?.date ?? $0.commit.author?.date ?? .distantPast,
                   message: $0.commit.message)
        }
    }

    /// When each commit that ended a push to `branch` was pushed, for the
    /// pushes and merges since `since`, newest first
    /// (`GET /repos/{owner}/{repo}/activity`). Only the last commit of a
    /// push is named, so only it gets a time here.
    func pushTimes(in repo: String, branch: String, since: Date, token: String) async throws -> [String: Date] {
        let query = [URLQueryItem(name: "ref", value: "refs/heads/\(branch)"),
                     URLQueryItem(name: "direction", value: "desc")]
        var times: [String: Date] = [:]
        _ = try await pages("/repos/\(repo)/activity", query: query, token: token) { (page: [Activity]) in
            for activity in page where activity.timestamp >= since {
                guard let after = activity.after, activity.activityType != "branch_deletion" else { continue }
                // Newest first: an earlier push of the same commit wins.
                times[after.lowercased()] = activity.timestamp
            }
            // Stop once a page reaches back past `since`.
            return page.last.map { $0.timestamp >= since } ?? false
        }
        return times
    }

    // MARK: Paging

    /// Every page of a listing, up to `maxPages`, following GitHub's `next`
    /// links.
    private func pages<Page: Decodable>(_ path: String, query: [URLQueryItem] = [],
                                        token: String) async throws -> [Page] {
        try await pages(path, query: query, token: token) { (_: Page) in true }
    }

    /// The pages of a listing while `more` says to go on after each one.
    private func pages<Page: Decodable>(_ path: String, query: [URLQueryItem], token: String,
                                        more: (Page) -> Bool) async throws -> [Page] {
        guard var components = URLComponents(url: Self.baseURL.appendingPathComponent(path),
                                             resolvingAgainstBaseURL: false) else {
            throw Failure.unreadable
        }
        components.queryItems = query + [URLQueryItem(name: "per_page", value: "100")]
        var next = components.url
        var result: [Page] = []
        while let url = next, result.count < Self.maxPages {
            let (page, response): (Page, _) = try await read(url, token: token)
            result.append(page)
            guard more(page) else { break }
            next = Self.nextPage(response)
        }
        return result
    }

    // MARK: One request

    /// One GET and what it answered, decoded.
    private func read<Body: Decodable>(_ url: URL, token: String) async throws -> (Body, HTTPURLResponse) {
        let (data, response) = try await get(url, token: token)
        do {
            return (try Self.decoder.decode(Body.self, from: data), response)
        } catch {
            throw Failure.unreadable
        }
    }

    /// One GET, counted against the budget.
    private func get(_ url: URL, token: String) async throws -> (Data, HTTPURLResponse) {
        try budget.take()
        var request = URLRequest(url: url, timeoutInterval: Self.requestTimeout)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Failure.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.unreachable }
        if let failure = Self.failure(http, body: data, now: now()) { throw failure }
        return (data, http)
    }

    /// What a non-2xx answer means. GitHub says "rate limited" with 403 or
    /// 429 and either no requests remaining (wait until the reset time), a
    /// `Retry-After` (a secondary limit), or neither but a message that
    /// says so (wait a minute).
    static func failure(_ response: HTTPURLResponse, body: Data = Data(), now: Date) -> Failure? {
        let status = response.statusCode
        switch status {
        case 200..<300:
            return nil
        case 401:
            return .tokenStopped
        case 403, 429:
            if let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) {
                return .rateLimited(until: now.addingTimeInterval(max(seconds, 0)))
            }
            if response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
                let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init)
                return .rateLimited(until: reset.map { max(Date(timeIntervalSince1970: $0), now) }
                    ?? now.addingTimeInterval(defaultWait))
            }
            let saysLimited = String(decoding: body, as: UTF8.self).range(of: "rate limit", options: .caseInsensitive)
            return status == 429 || saysLimited != nil ? .rateLimited(until: now.addingTimeInterval(defaultWait))
                : .refused(status: status)
        default:
            return .refused(status: status)
        }
    }

    /// The `next` link of GitHub's `Link` header, if any.
    static func nextPage(_ response: HTTPURLResponse) -> URL? {
        guard let header = response.value(forHTTPHeaderField: "Link") else { return nil }
        for part in header.split(separator: ",") {
            let pieces = part.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard pieces.dropFirst().contains(where: { $0 == "rel=\"next\"" }),
                  let link = pieces.first, link.hasPrefix("<"), link.hasSuffix(">") else { continue }
            return URL(string: String(link.dropFirst().dropLast()))
        }
        return nil
    }

    static func timestamp(_ date: Date) -> String {
        date.formatted(.iso8601)
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = parseTime(text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "not a time: \(text)"))
            }
            return date
        }
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    /// GitHub's times: ISO 8601, with or without fractions of a second.
    static func parseTime(_ text: String) -> Date? {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains("."))
        return try? style.parse(text)
    }

    // MARK: GitHub's shapes

    private struct User: Decodable {
        let id: GitHubUserID
    }

    private struct InstallationsPage: Decodable {
        struct Installation: Decodable {
            struct Account: Decodable {
                let login: String
                let type: String?
            }

            let id: Int
            let account: Account
        }

        let installations: [Installation]
    }

    private struct ReposPage: Decodable {
        struct Repository: Decodable {
            let fullName: String
            let `private`: Bool
            let defaultBranch: String
            let pushedAt: Date?
        }

        let repositories: [Repository]
    }

    private struct CommitItem: Decodable {
        struct Details: Decodable {
            struct Person: Decodable {
                let date: Date?
            }

            let author: Person?
            let committer: Person?
            let message: String
        }

        let sha: String
        let commit: Details
    }

    private struct Activity: Decodable {
        let after: String?
        let timestamp: Date
        let activityType: String?
    }
}

/// How many requests one run may still make. Shared by everything the run
/// calls, so it holds across accounts and repos.
final class RequestBudget: @unchecked Sendable {
    private let remaining: Locked<Int>

    init(_ requests: Int) {
        remaining = Locked(requests)
    }

    /// Takes one request, or throws `outOfRequests` when none is left.
    func take() throws {
        try remaining.withLock { count in
            guard count > 0 else { throw GitHubHistory.Failure.outOfRequests }
            count -= 1
        }
    }
}
