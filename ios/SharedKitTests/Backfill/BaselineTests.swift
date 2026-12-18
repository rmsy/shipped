// BaselineTests.swift
import XCTest
@testable import SharedKit

/// The 28 days before setup, read from GitHub for the goal step. December
/// 16, 2026 runs from 10:00 UTC (4:00 AM in Chicago), so the 28 days run
/// from November 18 to December 15.
final class BaselineTests: XCTestCase {
    private var github: FakeGitHub!
    private var settings: UserSettings!
    private var chicago: TimeZone!
    private var now: Date!

    override func setUpWithError() throws {
        try super.setUpWithError()
        github = FakeGitHub()
        settings = try Lock.settings()
        chicago = try Counting.chicago()
        now = try Counting.time("2026-12-16T18:00:00Z")
    }

    private func read(held: Set<GitHubUserID> = [Counting.isaac], timeLimit: TimeInterval = 5,
                      token: @escaping @Sendable (GitHubUserID) async throws -> String = { _ in "ghu_token" })
        async -> Baseline.Days? {
        await Baseline.read(access: github.access(held: held, now: now, token: token), settings: settings, now: now,
                            timeZone: chicago, timeLimit: timeLimit)
    }

    private func count(_ days: Baseline.Days?, _ day: String) throws -> Int? {
        let key = try Counting.day(day)
        return days?.days.first { $0.day == key }?.commits
    }

    func testCountsEachDayFromGitHubsAnswers() async throws {
        github.installations([(1, "rmsy", false), (2, "acme", true)])
        github.repos(of: 1, [("rmsy/shipped", false, "2026-12-16T00:00:00Z")])
        github.repos(of: 2, [("acme/api", true, "2026-12-15T00:00:00Z")])
        github.commits(in: "rmsy/shipped", [(sha(1), "2026-12-15T15:00:00Z", "Ship it"),
                                            (sha(2), "2026-12-15T09:00:00Z", "Before 4 AM"),
                                            (sha(3), "2026-12-16T12:00:00Z", "Today"),
                                            (sha(4), "2026-11-18T11:00:00Z", "First day")])
        // The same commit reached through a second repo counts once.
        github.commits(in: "acme/api", [(sha(1), "2026-12-15T15:00:00Z", "Ship it"),
                                        (sha(5), "2026-12-01T20:00:00Z", "Work")])

        let days = await read()

        XCTAssertEqual(days?.days.count, 28)
        XCTAssertEqual(days?.days.first?.day, try Counting.day("2026-11-18"))
        XCTAssertEqual(days?.days.last?.day, try Counting.day("2026-12-15"))
        XCTAssertEqual(try count(days, "2026-12-15"), 1)
        XCTAssertEqual(try count(days, "2026-12-14"), 1)
        XCTAssertEqual(try count(days, "2026-11-18"), 1)
        XCTAssertEqual(try count(days, "2026-12-01"), 1)
        XCTAssertEqual(days?.total, 4)
        XCTAssertEqual(try XCTUnwrap(days?.perDay), 4.0 / 28, accuracy: 0.0001)
        let query = try XCTUnwrap(github.asked("/repos/rmsy/shipped/commits").first?.url?.query)
        XCTAssertTrue(query.contains("author=user406387"))
        XCTAssertTrue(query.contains("since=2026-11-18T10:00:00Z"))
        XCTAssertTrue(query.contains("until=2026-12-16T10:00:00Z"))
    }

    func testReposLastPushedBeforeTheWindowAreNotRead() async throws {
        github.isaacsRepos()
        github.commits(in: "rmsy/shipped", [])

        _ = await read()

        XCTAssertTrue(github.asked("/repos/rmsy/old/commits").isEmpty)
        XCTAssertEqual(github.asked("/repos/rmsy/shipped/commits").count, 1)
    }

    func testARepoGitHubWontListCountsNothingAndTheRestCount() async throws {
        github.repos(of: 1, [("rmsy/shipped", false, "2026-12-16T00:00:00Z"), ("rmsy/empty", false, "2026-12-10T00:00:00Z")])
        github.installations([(1, "rmsy", false)])
        github.commits(in: "rmsy/shipped", [(sha(1), "2026-12-15T15:00:00Z", "Ship it")])
        github.answer("/repos/rmsy/empty/commits", status: 409, #"{"message":"Git Repository is empty."}"#)

        let days = await read()

        XCTAssertEqual(days?.total, 1)
    }

    func testNoCommitsAtAllIs28EmptyDays() async throws {
        github.isaacsRepos()
        github.commits(in: "rmsy/shipped", [])

        let days = await read()

        XCTAssertEqual(days?.days.count, 28)
        XCTAssertEqual(days?.total, 0)
        XCTAssertEqual(days?.perDay, 0)
    }

    func testASlowGitHubGivesUp() async throws {
        github.isaacsRepos()
        github.commits(in: "rmsy/shipped", [(sha(1), "2026-12-15T15:00:00Z", "Ship it")])
        github.delay = 2

        let started = Date()
        let days = await read(timeLimit: 0.2)

        XCTAssertNil(days)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.5)
    }

    func testNoTokenHereReadsNothing() async throws {
        github.isaacsRepos()

        let days = await read(held: [])

        XCTAssertNil(days)
        XCTAssertTrue(github.requests.isEmpty)
    }

    func testAnExpiredTokenGivesNothingQuietly() async throws {
        github.isaacsRepos()

        let days = await read(token: expiredToken)

        XCTAssertNil(days)
        XCTAssertTrue(github.requests.isEmpty)
    }

    func testARateLimitedAnswerGivesNothing() async throws {
        github.answer("/user/installations", status: 403, #"{"message":"API rate limit exceeded"}"#,
                      headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1797400000"])

        let days = await read()

        XCTAssertNil(days)
        XCTAssertEqual(github.requests.count, 1)
    }
}
