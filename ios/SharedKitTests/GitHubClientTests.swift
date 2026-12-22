// GitHubClientTests.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The requests the device's one GitHub client (`GitHubHistory`) sends, and
/// what the caller of one gets for each answer. `GitHubHistoryTests` covers
/// what the listings read, and the answers' waiting times.
final class GitHubClientTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_350_531)
    private var github: FakeGitHub!

    override func setUp() {
        super.setUp()
        github = FakeGitHub()
    }

    private func client(requests: Int = 20) -> GitHubHistory {
        GitHubHistory(budget: RequestBudget(requests), now: { [now] in now }, transport: github.transport)
    }

    /// What asking for the token's account throws, once GitHub answers it
    /// with `status`.
    private func failure(_ status: Int, _ body: String = "{}",
                         headers: [String: String] = [:]) async -> GitHubHistory.Failure? {
        github.answer("/user", status: status, body, headers: headers)
        do {
            _ = try await client().user(token: "ghu_token")
            return nil
        } catch {
            return error as? GitHubHistory.Failure
        }
    }

    // MARK: Requests

    func testTheTokensAccountIsReadFromUser() async throws {
        github.answer("/user", #"{"login":"rmsy","id":406387,"name":null,"created_at":"2010-09-21T00:00:00Z"}"#)

        let account = try await client().user(token: "ghu_token")

        XCTAssertEqual(account, 406_387)
        XCTAssertEqual(github.requests.map { $0.url?.absoluteString }, ["https://api.github.com/user"])
    }

    func testEveryRequestCarriesTheSameHeaders() async throws {
        github.answer("/user", #"{"id":406387}"#)
        github.answer("/user/installations", #"{"installations":[]}"#,
                      headers: ["Link": #"<https://api.github.com/user/installations?per_page=100&page=2>; rel="next""#])
        github.answer("/user/installations?page=2", #"{"installations":[]}"#)

        _ = try await client().user(token: "ghu_token")
        _ = try await client().installations(token: "ghu_token")

        XCTAssertEqual(github.requests.count, 3)
        for request in github.requests {
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-GitHub-Api-Version"), "2022-11-28")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ghu_token")
        }
    }

    func testAListingAsksForFullPagesUntilThereIsNoNext() async throws {
        github.answer("/user/installations", #"{"installations":[{"id":1,"account":{"login":"rmsy","type":"User"}}]}"#,
                      headers: ["Link": #"<https://api.github.com/user/installations?per_page=100&page=2>; rel="next""#])
        github.answer("/user/installations?page=2",
                      #"{"installations":[{"id":2,"account":{"login":"acme","type":"Organization"}}]}"#)

        let installations = try await client().installations(token: "ghu_token")

        XCTAssertEqual(installations.map(\.id), [1, 2])
        XCTAssertEqual(github.requests.map { $0.url?.query }, ["per_page=100", "per_page=100&page=2"])
    }

    // MARK: Answers

    func testA401StopsTheTokenAndIsNotAskedAgain() async {
        let failure = await failure(401, #"{"message":"Bad credentials"}"#)
        XCTAssertEqual(failure, .tokenStopped)
        XCTAssertEqual(github.requests.count, 1)
    }

    func testA403WithNoRequestsLeftIsARateLimit() async {
        let failure = await failure(403, headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1797354000"])
        XCTAssertEqual(failure, .rateLimited(until: Date(timeIntervalSince1970: 1_797_354_000)))
    }

    func testA403ThatIsNoRateLimitIsRefusedAndKeepsTheToken() async {
        let failure = await failure(403, #"{"message":"Resource not accessible by integration"}"#,
                                    headers: ["X-RateLimit-Remaining": "4999"])
        XCTAssertEqual(failure, .refused(status: 403))
    }

    func testAnAnswerThatIsNoAccountIsUnreadable() async {
        let failure = await failure(200, #"{"login":"rmsy"}"#)
        XCTAssertEqual(failure, .unreadable)
    }
}
