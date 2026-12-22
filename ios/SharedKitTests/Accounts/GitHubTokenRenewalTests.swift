// GitHubTokenRenewalTests.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Two callers renewing one account's token at once: GitHub refuses a
/// refresh token used twice, so they share one renewal (#404).
final class GitHubTokenRenewalTests: XCTestCase {
    private let sent = Calls<URLRequest>()
    private let storage = InMemoryTokenStorage()
    /// Holds the Worker's answer back until the test lets it go.
    private let answer = DispatchSemaphore(value: 0)

    override func setUp() {
        super.setUp()
        TokenMockURLProtocol.handler = { [sent, answer] request in
            sent.record(request)
            _ = answer.wait(timeout: .now() + 10)
            return TokenMockURLProtocol.json(
                #"{"access_token":"ghu_new","refresh_token":"ghr_new","expires_in":28800}"#
            )
        }
    }

    override func tearDown() {
        answer.signal()
        TokenMockURLProtocol.reset()
        super.tearDown()
    }

    /// A manager whose token expires in a minute.
    private func manager() async throws -> TokenManager {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TokenMockURLProtocol.self]
        let manager = TokenManager(storage: storage, workerBaseURL: try XCTUnwrap(URL(string: "https://worker.invalid")),
                                   session: URLSession(configuration: configuration))
        try await manager.store(Tokens(accessToken: "ghu_old", refreshToken: "ghr_old",
                                       accessExpiresAt: Date().addingTimeInterval(60), refreshExpiresAt: nil))
        return manager
    }

    private func waitUntilAsked() async throws {
        for _ in 0..<500 where sent.requests.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(sent.requests.isEmpty, "the Worker was never asked")
    }

    func testTwoRenewalsAtOnceAskGitHubOnce() async throws {
        let manager = try await manager()
        let first = Task { try await manager.currentAccessToken() }
        let second = Task { try await manager.currentAccessToken() }
        let forced = Task { try await manager.forceRefresh() }
        try await waitUntilAsked()
        // Time for a second request, if one were coming.
        try await Task.sleep(nanoseconds: 200_000_000)
        answer.signal()

        let tokens = try await [first.value, second.value, forced.value]

        XCTAssertEqual(tokens, ["ghu_new", "ghu_new", "ghu_new"])
        XCTAssertEqual(sent.requests.count, 1)
    }

    func testAFailedRenewalIsNotKept() async throws {
        let manager = try await manager()
        TokenMockURLProtocol.handler = { [sent] request in
            sent.record(request)
            return TokenMockURLProtocol.json("{}", status: 503)
        }
        for _ in 0..<2 {
            do {
                _ = try await manager.currentAccessToken()
                XCTFail("expected a failure")
            } catch {
                XCTAssertEqual(error as? TokenManagerError, .tokenRequestFailed(status: 503, summary: "{}"))
            }
        }
        XCTAssertEqual(sent.requests.count, 2, "the next caller asks again")
    }

    func testACancelledCallerStopsWaitingAndTheRenewalIsStillSaved() async throws {
        let manager = try await manager()
        let caller = Task { try await manager.currentAccessToken() }
        try await waitUntilAsked()

        caller.cancel()
        do {
            _ = try await caller.value
            XCTFail("expected a cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        // The Worker answers only now, after the caller left.
        answer.signal()
        let token = try await manager.currentAccessToken()
        XCTAssertEqual(token, "ghu_new")
        XCTAssertEqual(try storage.getString(account: TokenManager.refreshAccount), "ghr_new")
        XCTAssertEqual(sent.requests.count, 1)
    }

    func testEveryCallerGetsTheAccountsOneManager() throws {
        let client = try workerClient()
        let elsewhere = WorkerClient(baseURL: try XCTUnwrap(URL(string: "https://staging.invalid")))
        let manager = GitHubTokenStore().manager(for: 1, client: client)

        // As `AccountRefresh` and `GitHubAccess` ask, each with its own store.
        let tokens: GitHubTokenStoring = GitHubTokenStore()
        XCTAssertTrue(tokens.manager(for: 1, client: client) === manager)
        XCTAssertFalse(tokens.manager(for: 2, client: client) === manager, "another account")
        XCTAssertFalse(tokens.manager(for: 1, client: elsewhere) === manager, "another Worker")
    }
}
