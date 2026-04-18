// GitHubClientTests.swift
import XCTest
@testable import SharedKit

/// Unit tests for `GitHubClient`'s new endpoints: `/user/installations`,
/// `/search/commits`, and the reset-time boundary computation.
final class GitHubClientTests: XCTestCase {
    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func makeClient() -> GitHubClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        return GitHubClient(session: session, tokenProvider: { "token" })
    }

    // MARK: - fetchInstallationIds

    func testFetchInstallationIdsReturnsIds() async throws {
        var seenPath: String?
        MockURLProtocol.handler = { req in
            seenPath = req.url!.absoluteString
            return MockURLProtocol.json(#"""
            {"total_count":2,"installations":[{"id":42,"other":"ignored"},{"id":99}]}
            """#)
        }

        let ids = try await makeClient().fetchInstallationIds()
        XCTAssertEqual(ids, [42, 99])
        XCTAssertTrue(seenPath?.contains("/user/installations") == true,
                      "expected call to /user/installations, got \(seenPath ?? "nil")")
    }

    func testFetchInstallationIdsEmpty() async throws {
        MockURLProtocol.handler = { _ in
            MockURLProtocol.json(#"{"total_count":0,"installations":[]}"#)
        }
        let ids = try await makeClient().fetchInstallationIds()
        XCTAssertTrue(ids.isEmpty)
    }

    // MARK: - fetchTodayCounts: commit search

    func testFetchTodayCountsUsesSearchCommitsAndFilters() async throws {
        var commitsQueryURL: String?
        MockURLProtocol.handler = { req in
            let url = req.url!.absoluteString
            if url.contains("/search/commits") {
                commitsQueryURL = url
                return MockURLProtocol.json(#"""
                {"items":[
                  {"sha":"a","repository":{"full_name":"acme/widget"}},
                  {"sha":"b","repository":{"full_name":"acme/widget"}},
                  {"sha":"c","repository":{"full_name":"forbidden/secret"}}
                ]}
                """#)
            }
            return MockURLProtocol.json(#"{"items":[]}"#)
        }

        let filter = Filter(
            includeOrgs: [],
            excludeOrgs: ["forbidden"],
            includeRepos: [],
            excludeRepos: []
        )
        let since = Date(timeIntervalSince1970: 1_700_000_000)

        let counts = try await makeClient().fetchTodayCounts(
            login: "alice",
            filter: filter,
            since: since
        )

        // Two commits in acme/widget; forbidden/secret is filtered out.
        XCTAssertEqual(counts.commits, 2)
        XCTAssertEqual(counts.prsClosed, 0)
        XCTAssertEqual(counts.issuesClosed, 0)
        XCTAssertEqual(counts.date, since)

        let q = try XCTUnwrap(commitsQueryURL)
        XCTAssertTrue(q.contains("search/commits"))
        XCTAssertTrue(q.contains("author") && q.contains("alice"),
                      "query should restrict to alice's commits: \(q)")
    }

    func testFetchTodayCountsCommitWithoutRepoIsDropped() async throws {
        MockURLProtocol.handler = { req in
            if req.url!.absoluteString.contains("/search/commits") {
                return MockURLProtocol.json(#"""
                {"items":[{"sha":"x"}]}
                """#)
            }
            return MockURLProtocol.json(#"{"items":[]}"#)
        }
        let counts = try await makeClient().fetchTodayCounts(
            login: "alice",
            filter: Filter(),
            since: Date()
        )
        XCTAssertEqual(counts.commits, 0)
    }

    // MARK: - mostRecentResetBoundary

    func testResetBoundaryReturnsTodayResetWhenNowIsAfter() {
        let tz = TimeZone(identifier: "UTC")!
        let cal = calendar(in: tz)
        let now = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 9, minute: 0
        ))!
        let expected = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 4, minute: 0
        ))!
        XCTAssertEqual(
            GitHubClient.mostRecentResetBoundary(now: now, resetMinutesPastMidnight: 240, timezone: tz),
            expected
        )
    }

    func testResetBoundaryReturnsYesterdayResetWhenNowIsBefore() {
        let tz = TimeZone(identifier: "UTC")!
        let cal = calendar(in: tz)
        let now = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 2, minute: 0
        ))!
        let expected = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 17, hour: 4, minute: 0
        ))!
        XCTAssertEqual(
            GitHubClient.mostRecentResetBoundary(now: now, resetMinutesPastMidnight: 240, timezone: tz),
            expected
        )
    }

    func testResetBoundaryAtMidnightReset() {
        let tz = TimeZone(identifier: "UTC")!
        let cal = calendar(in: tz)
        let now = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 0, minute: 30
        ))!
        // Midnight reset → boundary is today's 00:00 (now is past it).
        let expected = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 0, minute: 0
        ))!
        XCTAssertEqual(
            GitHubClient.mostRecentResetBoundary(now: now, resetMinutesPastMidnight: 0, timezone: tz),
            expected
        )
    }

    func testResetBoundaryHonorsNonUTCTimezone() {
        let tz = TimeZone(identifier: "America/Los_Angeles")!
        let cal = calendar(in: tz)
        // 06:00 PT reset; now is 05:00 PT → boundary is yesterday 06:00 PT.
        let now = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 5, minute: 0
        ))!
        let expected = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 17, hour: 6, minute: 0
        ))!
        XCTAssertEqual(
            GitHubClient.mostRecentResetBoundary(now: now, resetMinutesPastMidnight: 360, timezone: tz),
            expected
        )
    }

    // MARK: - Helpers

    private func calendar(in tz: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }
}
