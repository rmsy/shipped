// BackfillTestSupport.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// GitHub's REST API, answering from canned bodies by path, and recording
/// each request it was sent.
final class FakeGitHub: @unchecked Sendable {
    struct Answer {
        var status = 200
        var body: String
        var headers: [String: String] = [:]
    }

    private let lock = NSLock()
    private var answers: [String: Answer] = [:]
    private var made: [URLRequest] = []
    /// How long each answer takes.
    var delay: TimeInterval = 0

    /// Answers `path` (with "?page=N" for a later page) with `body`.
    func answer(_ path: String, status: Int = 200, _ body: String, headers: [String: String] = [:]) {
        lock.withLock { answers[path] = Answer(status: status, body: body, headers: headers) }
    }

    var requests: [URLRequest] { lock.withLock { made } }

    /// The paths asked for, in order.
    var paths: [String] { requests.compactMap { $0.url?.path } }

    /// The requests for `path`.
    func asked(_ path: String) -> [URLRequest] { requests.filter { $0.url?.path == path } }

    var transport: GitHubHistory.Transport {
        { [self] request in
            lock.withLock { made.append(request) }
            if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            let url = try XCTUnwrap(request.url)
            let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "page" }?.value
            let key = url.path + (page.map { "?page=\($0)" } ?? "")
            let answer = lock.withLock { answers[key] } ?? Answer(status: 404, body: #"{"message":"Not Found"}"#)
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil,
                                                         headerFields: answer.headers))
            return (Data(answer.body.utf8), response)
        }
    }

    // MARK: Bodies

    /// One installation, `id`, on `owner`'s account.
    func installations(_ owners: [(id: Int, login: String, organization: Bool)]) {
        let items = owners.map {
            #"{"id":\#($0.id),"account":{"login":"\#($0.login)","type":"\#($0.organization ? "Organization" : "User")"}}"#
        }
        answer("/user/installations", #"{"total_count":\#(items.count),"installations":[\#(items.joined(separator: ","))]}"#)
    }

    func repos(of installation: Int, _ repos: [(name: String, private: Bool, pushedAt: String)]) {
        let items = repos.map {
            #"{"full_name":"\#($0.name)","private":\#($0.private),"default_branch":"main","pushed_at":"\#($0.pushedAt)"}"#
        }
        answer("/user/installations/\(installation)/repositories",
               #"{"total_count":\#(items.count),"repositories":[\#(items.joined(separator: ","))]}"#)
    }

    func commits(in repo: String, _ commits: [(sha: String, at: String, message: String)]) {
        let items = commits.map {
            #"{"sha":"\#($0.sha)","commit":{"message":"\#($0.message)","author":{"date":"\#($0.at)"},"committer":{"date":"\#($0.at)"}}}"#
        }
        answer("/repos/\(repo)/commits", "[\(items.joined(separator: ","))]")
    }

    func activity(in repo: String, _ pushes: [(after: String, at: String)]) {
        let items = pushes.map { #"{"after":"\#($0.after)","timestamp":"\#($0.at)","activity_type":"push","ref":"refs/heads/main"}"# }
        answer("/repos/\(repo)/activity", "[\(items.joined(separator: ","))]")
    }

    /// Isaac's account reaching rmsy/shipped, pushed to recently, and
    /// rmsy/old, last pushed long ago.
    func isaacsRepos() {
        installations([(1, "rmsy", false)])
        repos(of: 1, [("rmsy/shipped", false, "2026-12-16T00:00:00Z"), ("rmsy/old", true, "2025-01-01T00:00:00Z")])
    }
}

/// A full commit SHA made from a small number; its `CommitID` is
/// `Counting.id(number)`.
func sha(_ number: Int) -> String {
    let hex = String(number, radix: 16)
    return String(repeating: "0", count: 12 - hex.count) + hex + String(repeating: "f", count: 28)
}

extension FakeGitHub {
    /// Access through this fake for `held` accounts, with each token from
    /// `token` (which may throw, as an expired one does).
    func access(held: Set<GitHubUserID> = [Counting.isaac], now: Date,
                token: @escaping @Sendable (GitHubUserID) async throws -> String = { _ in "ghu_token" })
        -> GitHubAccess {
        GitHubAccess(heldAccounts: { held }, accessToken: token, now: { now }, transport: transport)
    }
}

/// GitHub refusing to renew a token, as for an expired or revoked one.
let expiredToken: @Sendable (GitHubUserID) async throws -> String = { _ in
    throw TokenManagerError.tokenRequestFailed(status: 401, summary: "bad_refresh_token")
}
