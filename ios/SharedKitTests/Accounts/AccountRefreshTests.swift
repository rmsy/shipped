// AccountRefreshTests.swift
import XCTest
@testable import SharedKit

/// Refreshing linked accounts on a device that holds a GitHub token.
final class AccountRefreshTests: IngestTestCase {
    private var keys: FakeLinkKeys!
    private var tokens: FakeTokens!
    private var asked: Calls<GitHubUserID>!
    private var state = RefreshState()
    private var answer: Result<RefreshResponse, Error> = .failure(WorkerError.unreachable)
    private var tokenError: Error?

    override func setUpWithError() throws {
        try super.setUpWithError()
        keys = FakeLinkKeys([Counting.isaac: try key("a")])
        tokens = FakeTokens()
        try tokens.give(Counting.isaac)
        asked = Calls()
        answer = .success(RefreshResponse(account: WireAccount(id: Counting.isaac, login: "rmsy", state: .active)))
    }

    @discardableResult
    private func run(at time: String) async throws -> [GitHubUserID: AccountRefresh.Outcome] {
        let answer = answer, tokenError = tokenError
        let now = try Counting.time(time)
        let refresh = AccountRefresh(accessToken: { _ in
            if let tokenError { throw tokenError }
            return "ghu_fresh"
        }, refresh: { [asked] account, request, _ in
            XCTAssertEqual(request.githubToken, "ghu_fresh")
            asked?.record(account)
            return try answer.get()
        }, tokens: tokens, keys: keys, store: store, decideLock: lockDecider(at: now))
        return await refresh.run(state: &state, now: now)
    }

    func testRefreshPicksUpARenamedAccount() async throws {
        let outcomes = try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .refreshed])
        XCTAssertEqual(try account()?.login, "rmsy")
        XCTAssertEqual(state.refreshedAt[Counting.isaac], try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertEqual(state.logins[Counting.isaac], "rmsy")
    }

    func testRunsAboutDaily() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        try await run(at: "2026-12-17T07:59:00Z")
        XCTAssertEqual(asked.requests.count, 1)
        try await run(at: "2026-12-17T08:00:00Z")
        XCTAssertEqual(asked.requests.count, 2)
    }

    func testAUsernameChangedByAPushRefreshesAtOnce() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        try store.update(.settings) { settings in
            _ = AccountChanges.apply([WireAccount(id: Counting.isaac, login: "isaac", state: .active)], refused: [:],
                                     to: &settings, at: try Counting.time("2026-12-16T12:30:00Z"))
        }

        try await run(at: "2026-12-16T13:00:00Z")

        XCTAssertEqual(asked.requests.count, 2)
    }

    func testOnlyADeviceWithATokenRefreshes() async throws {
        try tokens.delete(for: Counting.isaac)
        let outcomes = try await run(at: "2026-12-16T12:00:00Z")
        XCTAssertEqual(outcomes, [:])
        XCTAssertTrue(asked.requests.isEmpty)
    }

    func testAnExpiredTokenStopsQuietly() async throws {
        tokenError = TokenManagerError.oauthError(code: "bad_refresh_token", description: nil)
        let settings = try store.read(.settings)

        let outcomes = try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .tokenStopped])
        XCTAssertTrue(asked.requests.isEmpty)
        XCTAssertEqual(try store.read(.settings), settings, "nothing changes, so nothing locks")
    }

    func testARevokedTokenStopsQuietly() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .githubTokenInvalid), status: 401))
        let settings = try store.read(.settings)

        let outcomes = try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .tokenStopped])
        XCTAssertEqual(try store.read(.settings), settings)
    }

    func testGitHubNoLongerLettingShippedReadMarksTheAccount() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .needsReconnect), status: 409))

        let outcomes = try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .needsReconnect])
        XCTAssertEqual(try account()?.state, .needsReconnect)
    }

    func testATokenReachingNoInstallationMarksTheAppInstalledNowhere() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .appNotInstalled), status: 422))

        let outcomes = try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .appNotInstalled])
        XCTAssertEqual(try account()?.state, .appNotInstalled)
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock?.reason, .notSetUp, "the lock decided again")
    }

    func testNoAnswerWhileRenewingTheTokenIsTriedAgainNextTime() async throws {
        for error: Error in [URLError(.notConnectedToInternet),
                             TokenManagerError.tokenRequestFailed(status: 503, summary: nil),
                             TokenManagerError.tokenRequestFailed(status: 429, summary: nil)] {
            tokenError = error
            let outcomes = try await run(at: "2026-12-16T12:00:00Z")
            XCTAssertEqual(outcomes, [Counting.isaac: .failed], "\(error)")
            XCTAssertNil(state.refreshedAt[Counting.isaac])
        }
        XCTAssertTrue(AccountRefresh.stopsTheToken(TokenManagerError.tokenRequestFailed(status: 401, summary: nil)))
    }

    func testNoAnswerIsTriedAgainNextTime() async throws {
        answer = .failure(WorkerError.unreachable)
        let first = try await run(at: "2026-12-16T12:00:00Z")
        XCTAssertEqual(first, [Counting.isaac: .failed])
        XCTAssertNil(state.refreshedAt[Counting.isaac])
        try await run(at: "2026-12-16T12:01:00Z")
        XCTAssertEqual(asked.requests.count, 2)
    }
}
