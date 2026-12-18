// GitHubHistoryTests.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reading GitHub's REST API: what each answer means, paging and the
/// request budget.
final class GitHubHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_350_531)
    private var github: FakeGitHub!

    override func setUp() {
        super.setUp()
        github = FakeGitHub()
    }

    private func history(requests: Int = 20) -> GitHubHistory {
        GitHubHistory(budget: RequestBudget(requests), now: { [now] in now }, transport: github.transport)
    }

    private func response(_ status: Int, _ headers: [String: String] = [:]) throws -> HTTPURLResponse {
        try XCTUnwrap(HTTPURLResponse(url: GitHubHistory.baseURL, statusCode: status, httpVersion: nil,
                                      headerFields: headers))
    }

    // MARK: Answers

    func testAnOKAnswerIsNoFailure() throws {
        XCTAssertNil(GitHubHistory.failure(try response(200), now: now))
    }

    func testUnauthorizedStopsTheToken() throws {
        XCTAssertEqual(GitHubHistory.failure(try response(401), now: now), .tokenStopped)
    }

    func testNoRequestsLeftWaitsUntilTheReset() throws {
        let answer = try response(403, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1797354000"])
        XCTAssertEqual(GitHubHistory.failure(answer, now: now),
                       .rateLimited(until: Date(timeIntervalSince1970: 1_797_354_000)))
    }

    func testASecondaryLimitWaitsForRetryAfter() throws {
        XCTAssertEqual(GitHubHistory.failure(try response(429, ["Retry-After": "30"]), now: now),
                       .rateLimited(until: now.addingTimeInterval(30)))
        XCTAssertEqual(GitHubHistory.failure(try response(403, ["Retry-After": "90"]), now: now),
                       .rateLimited(until: now.addingTimeInterval(90)))
    }

    func testA429WithNoTimeWaitsAMinute() throws {
        XCTAssertEqual(GitHubHistory.failure(try response(429), now: now),
                       .rateLimited(until: now.addingTimeInterval(60)))
    }

    func testASecondaryLimitWithNoTimeWaitsAMinute() throws {
        let body = Data(#"{"message":"You have exceeded a secondary rate limit."}"#.utf8)
        XCTAssertEqual(GitHubHistory.failure(try response(403), body: body, now: now),
                       .rateLimited(until: now.addingTimeInterval(60)))
    }

    func testAnyOtherRefusalIsRefused() throws {
        XCTAssertEqual(GitHubHistory.failure(try response(403, ["X-RateLimit-Remaining": "12"]), now: now),
                       .refused(status: 403))
        XCTAssertEqual(GitHubHistory.failure(try response(409), now: now), .refused(status: 409))
    }

    func testTheNextLinkIsFollowedFromTheLinkHeader() throws {
        let link = #"<https://api.github.com/user/installations?per_page=100&page=2>; rel="next", "#
            + #"<https://api.github.com/user/installations?per_page=100&page=3>; rel="last""#
        XCTAssertEqual(GitHubHistory.nextPage(try response(200, ["Link": link]))?.absoluteString,
                       "https://api.github.com/user/installations?per_page=100&page=2")
        XCTAssertNil(GitHubHistory.nextPage(try response(200, ["Link": #"<https://x.invalid>; rel="prev""#])))
        XCTAssertNil(GitHubHistory.nextPage(try response(200)))
    }

    func testTimesWithAndWithoutFractionsRead() throws {
        XCTAssertEqual(GitHubHistory.parseTime("2026-12-16T12:00:00Z"), try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertNotNil(GitHubHistory.parseTime("2026-12-16T12:00:00.123Z"))
        XCTAssertNil(GitHubHistory.parseTime("yesterday"))
    }

    // MARK: Calls

    func testReachableListsEachOwnerAndEachRepoOnce() async throws {
        github.installations([(1, "rmsy", false), (2, "acme", true)])
        github.repos(of: 1, [("rmsy/shipped", false, "2026-12-16T00:00:00Z")])
        github.repos(of: 2, [("acme/api", true, "2026-12-15T00:00:00Z"), ("RMSY/shipped", false, "2026-12-16T00:00:00Z")])

        let reached = try await history().reachable(token: "ghu_token")

        XCTAssertEqual(reached.owners, [RepoCatalog.Owner(login: "rmsy", isOrganization: false),
                                        RepoCatalog.Owner(login: "acme", isOrganization: true)])
        XCTAssertEqual(reached.repos.map(\.fullName), ["rmsy/shipped", "acme/api"])
        XCTAssertEqual(reached.repos.last?.isPrivate, true)
        XCTAssertEqual(github.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer ghu_token")
    }

    func testAListingFollowsItsPages() async throws {
        github.answer("/user/installations", #"{"installations":[{"id":1,"account":{"login":"rmsy","type":"User"}}]}"#,
                      headers: ["Link": #"<https://api.github.com/user/installations?per_page=100&page=2>; rel="next""#])
        github.answer("/user/installations?page=2",
                      #"{"installations":[{"id":2,"account":{"login":"acme","type":"Organization"}}]}"#)

        let installations = try await history().installations(token: "ghu_token")

        XCTAssertEqual(installations.map(\.id), [1, 2])
    }

    func testCommitsAskForTheAuthorAndWindow() async throws {
        github.commits(in: "rmsy/shipped", [(sha(1), "2026-12-03T15:00:00Z", "Fix the thing")])

        let commits = try await history().commits(in: "rmsy/shipped", author: "rmsy",
                                                  since: try Counting.time("2026-12-01T00:00:00Z"),
                                                  until: try Counting.time("2026-12-09T00:00:00Z"), token: "t")

        XCTAssertEqual(commits, [GitHubHistory.Commit(sha: sha(1), committedAt: try Counting.time("2026-12-03T15:00:00Z"),
                                                      message: "Fix the thing")])
        let query = try XCTUnwrap(github.requests.first?.url?.query)
        XCTAssertTrue(query.contains("author=rmsy"))
        XCTAssertTrue(query.contains("since=2026-12-01T00:00:00Z"))
        XCTAssertTrue(query.contains("until=2026-12-09T00:00:00Z"))
    }

    func testPushTimesNameEachPushesLastCommit() async throws {
        github.activity(in: "rmsy/shipped", [(sha(2), "2026-12-05T12:00:00Z"), (sha(1), "2026-12-04T12:00:00Z"),
                                             (sha(9), "2026-11-20T12:00:00Z")])

        let times = try await history().pushTimes(in: "rmsy/shipped", branch: "main",
                                                  since: try Counting.time("2026-12-01T00:00:00Z"), token: "t")

        XCTAssertEqual(times, [sha(2): try Counting.time("2026-12-05T12:00:00Z"),
                               sha(1): try Counting.time("2026-12-04T12:00:00Z")])
        XCTAssertTrue(try XCTUnwrap(github.requests.first?.url?.query).contains("ref=refs/heads/main"))
    }

    func testARunStopsWhenItsRequestsRunOut() async throws {
        github.isaacsRepos()
        do {
            _ = try await history(requests: 1).reachable(token: "t")
            XCTFail("expected outOfRequests")
        } catch {
            XCTAssertEqual(error as? GitHubHistory.Failure, .outOfRequests)
        }
        XCTAssertEqual(github.requests.count, 1)
    }

    func testNoAnswerIsUnreachable() async throws {
        let history = GitHubHistory(budget: RequestBudget(5), now: { [now] in now }) { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await history.installations(token: "t")
            XCTFail("expected unreachable")
        } catch {
            XCTAssertEqual(error as? GitHubHistory.Failure, .unreachable)
        }
    }
}

/// Getting an account's token for a run.
final class GitHubAccessTests: XCTestCase {
    private func access(_ token: @escaping @Sendable (GitHubUserID) async throws -> String) -> GitHubAccess {
        GitHubAccess(heldAccounts: { [Counting.isaac] }, accessToken: token, now: { Date() },
                     transport: { _ in throw URLError(.notConnectedToInternet) })
    }

    func testARefusedRenewalIsAskedOnceMore() async throws {
        // Another renewal may have just replaced the token.
        let asks = Calls<GitHubUserID>()
        let token = try await access { account in
            asks.record(account)
            if asks.requests.count == 1 { throw TokenManagerError.oauthError(code: "bad_refresh_token", description: nil) }
            return "ghu_new"
        }.token(for: Counting.isaac)
        XCTAssertEqual(token, "ghu_new")
        XCTAssertEqual(asks.requests.count, 2)
    }

    func testATokenRefusedTwiceHasStopped() async {
        do {
            _ = try await access(expiredToken).token(for: Counting.isaac)
            XCTFail("expected tokenStopped")
        } catch {
            XCTAssertEqual(error as? GitHubHistory.Failure, .tokenStopped)
        }
    }

    func testNoAnswerWhileRenewingIsUnreachable() async {
        do {
            _ = try await access { _ in throw TokenManagerError.invalidResponse(summary: nil) }.token(for: Counting.isaac)
            XCTFail("expected unreachable")
        } catch {
            XCTAssertEqual(error as? GitHubHistory.Failure, .unreachable)
        }
    }
}
