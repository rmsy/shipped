// RepoListTests.swift
import XCTest
@testable import SharedKit

/// The orgs and repos the App reaches, read from GitHub into the synced
/// repo list.
final class RepoListTests: IngestTestCase {
    private var github: FakeGitHub!
    private var state = BackfillState()
    private let now = "2026-12-16T18:00:00Z"

    override func setUpWithError() throws {
        try super.setUpWithError()
        github = FakeGitHub()
        github.installations([(1, "rmsy", false), (2, "acme", true)])
        github.repos(of: 1, [("rmsy/shipped", false, "2026-12-16T00:00:00Z")])
        github.repos(of: 2, [("acme/api", true, "2026-12-15T00:00:00Z")])
    }

    @discardableResult
    private func refresh(force: Bool = false, at time: String? = nil, held: Set<GitHubUserID> = [Counting.isaac],
                         token: @escaping @Sendable (GitHubUserID) async throws -> String = { _ in "ghu_token" })
        async throws -> RepoList.Outcome {
        let at = try Counting.time(time ?? now)
        return try await RepoList.refresh(force: force, state: &state,
                                          access: github.access(held: held, now: at, token: token),
                                          store: store, now: at)
    }

    private var catalog: RepoCatalog {
        get throws { try store.read(.repoCatalog) }
    }

    func testSavesTheOrgsAndReposWithWhenTheyWereRead() async throws {
        let outcome = try await refresh()

        XCTAssertEqual(outcome, .updated)
        XCTAssertEqual(try catalog, RepoCatalog(
            owners: [RepoCatalog.Owner(login: "acme", isOrganization: true),
                     RepoCatalog.Owner(login: "rmsy", isOrganization: false)],
            repos: [RepoCatalog.Repo(fullName: "acme/api", isPrivate: true),
                    RepoCatalog.Repo(fullName: "rmsy/shipped", isPrivate: false)],
            updatedAt: try Counting.time(now)))
    }

    func testReadsAboutDaily() async throws {
        try await refresh()
        let asked = github.requests.count

        let soon = try await refresh(at: "2026-12-17T13:59:00Z")
        XCTAssertEqual(soon, .notDue)
        XCTAssertEqual(github.requests.count, asked)

        let later = try await refresh(at: "2026-12-17T14:00:00Z")
        XCTAssertEqual(later, .updated)
        XCTAssertEqual(try catalog.updatedAt, try Counting.time("2026-12-17T14:00:00Z"))
    }

    func testTheFilterScreensReadItEvenWhenFresh() async throws {
        try await refresh()
        let outcome = try await refresh(force: true, at: "2026-12-16T18:30:00Z")
        XCTAssertEqual(outcome, .updated)
    }

    func testADeviceWithNoTokenChangesNothingAndSaysSo() async throws {
        let before = RepoCatalog(repos: [RepoCatalog.Repo(fullName: "rmsy/shipped", isPrivate: false)],
                                 updatedAt: try Counting.time("2026-12-10T00:00:00Z"))
        try store.write { try $0.write(.repoCatalog, before) }

        let outcome = try await refresh(force: true, held: [])

        XCTAssertEqual(outcome, .cannotUpdate(needsToken: [Counting.isaac]))
        XCTAssertEqual(try catalog, before)
        XCTAssertTrue(github.requests.isEmpty)
        XCTAssertEqual(RepoList.needsToken(access: github.access(held: [], now: Date()), settings: try store.read(.settings)),
                       [Counting.isaac])
    }

    func testATokenForOnlySomeAccountsChangesNothing() async throws {
        try store.update(.settings) { $0.accounts.append(try Counting.account(Counting.work)) }

        let outcome = try await refresh(force: true)

        XCTAssertEqual(outcome, .cannotUpdate(needsToken: [Counting.work]))
        XCTAssertNil(try catalog.updatedAt)
    }

    func testAnExpiredTokenChangesNothingQuietly() async throws {
        let outcome = try await refresh(token: expiredToken)

        XCTAssertEqual(outcome, .cannotUpdate(needsToken: [Counting.isaac]))
        XCTAssertNil(try catalog.updatedAt)
    }

    func testRateLimitedWaitsForTheReset() async throws {
        github.answer("/user/installations", status: 429, "{}", headers: ["Retry-After": "600"])

        let outcome = try await refresh()
        let until = try Counting.time(now).addingTimeInterval(600)
        XCTAssertEqual(outcome, .rateLimited(until: until))
        XCTAssertEqual(state.rateLimitedUntil, until)
        XCTAssertNil(try catalog.updatedAt)

        let asked = github.requests.count
        let early = try await refresh(force: true, at: "2026-12-16T18:05:00Z")
        XCTAssertEqual(early, .rateLimited(until: until))
        XCTAssertEqual(github.requests.count, asked)
    }

    func testNoAnswerChangesNothing() async throws {
        let access = GitHubAccess(heldAccounts: { [Counting.isaac] }, accessToken: { _ in "t" }, now: { Date() },
                                  transport: { _ in throw URLError(.notConnectedToInternet) })
        let outcome = try await RepoList.refresh(force: true, state: &state, access: access, store: store,
                                                 now: try Counting.time(now))
        XCTAssertEqual(outcome, .offline)
        XCTAssertNil(try catalog.updatedAt)
    }

    func testAListAnotherDeviceReadLaterStays() async throws {
        let newer = RepoCatalog(repos: [], updatedAt: try Counting.time("2026-12-16T19:00:00Z"))
        try store.write { try $0.write(.repoCatalog, newer) }

        try await refresh(force: true)

        XCTAssertEqual(try catalog, newer)
    }

    func testNothingLinkedReadsNothing() async throws {
        try store.update(.settings) { $0.accounts = [] }
        let outcome = try await refresh(force: true)
        XCTAssertEqual(outcome, .nothingLinked)
        XCTAssertTrue(github.requests.isEmpty)
    }
}
