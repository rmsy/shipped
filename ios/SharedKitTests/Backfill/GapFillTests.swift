// GapFillTests.swift
import XCTest
@testable import SharedKit

/// Filling the hole the Worker's 7-day log can't, from GitHub. The device
/// last heard the log on December 1 and next on December 16 at noon UTC,
/// so the log could no longer send what was written from December 1 to
/// December 9 at noon. Days end at 4:00 AM in Chicago (10:00 UTC).
final class GapFillTests: IngestTestCase {
    private var github: FakeGitHub!
    private var state = BackfillState()
    private let now = "2026-12-16T18:00:00Z"

    override func setUpWithError() throws {
        try super.setUpWithError()
        github = FakeGitHub()
        github.isaacsRepos()
        state.heardFrom = try Counting.time("2026-12-01T00:00:00Z")
        try store.update(.deviceMarkers) { $0.logAsOf = try Counting.time("2026-12-16T12:00:00Z") }
        github.commits(in: "rmsy/shipped", [
            (sha(1), "2026-12-03T15:00:00Z", "Fix the shield\\n\\nLonger body"),
            // Committed late on December 1, pushed on December 4.
            (sha(4), "2026-12-02T01:00:00Z", "Pushed later"),
            // Pushed after the hole: the log has it.
            (sha(3), "2026-12-08T12:00:00Z", "Pushed after"),
        ])
        github.activity(in: "rmsy/shipped", [(sha(3), "2026-12-10T15:00:00Z"), (sha(4), "2026-12-04T15:00:00Z")])
    }

    @discardableResult
    private func run(at time: String? = nil, held: Set<GitHubUserID> = [Counting.isaac],
                     token: @escaping @Sendable (GitHubUserID) async throws -> String = { _ in "ghu_token" })
        async throws -> GapFill.Outcome {
        let at = try Counting.time(time ?? now)
        return try await GapFill.run(state: &state, access: github.access(held: held, now: at, token: token),
                                     store: store, now: at, timeZone: chicago)
    }

    private func ids(_ day: String) throws -> [CommitID] {
        try record(day).commits.map(\.id)
    }

    // MARK: Noticing a hole

    func testTheFirstLookOnlyRemembersTheLog() throws {
        var state = BackfillState()
        GapFill.note(logAsOf: try Counting.time("2026-12-16T12:00:00Z"), in: &state)
        XCTAssertEqual(state.heardFrom, try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertTrue(state.gaps.isEmpty)
    }

    func testALogHeardWithinAWeekLeavesNoHole() throws {
        var state = BackfillState()
        state.heardFrom = try Counting.time("2026-12-10T00:00:00Z")
        GapFill.note(logAsOf: try Counting.time("2026-12-16T23:00:00Z"), in: &state)
        XCTAssertTrue(state.gaps.isEmpty)
        XCTAssertEqual(state.heardFrom, try Counting.time("2026-12-16T23:00:00Z"))
    }

    func testALogHeardMoreThanAWeekLaterLeavesAHole() throws {
        var state = BackfillState()
        state.heardFrom = try Counting.time("2026-12-01T00:00:00Z")
        GapFill.note(logAsOf: try Counting.time("2026-12-16T12:00:00Z"), in: &state)
        XCTAssertEqual(state.gaps, [BackfillState.Gap(start: try Counting.time("2026-11-30T23:00:00Z"),
                                                      end: try Counting.time("2026-12-09T13:00:00Z"))])
    }

    func testNoLogAnswerYetLeavesNoHole() throws {
        var state = BackfillState()
        GapFill.note(logAsOf: nil, in: &state)
        XCTAssertEqual(state, BackfillState())
    }

    // MARK: Filling it

    func testFillsTheMissingDaysOnce() async throws {
        let outcome = try await run()

        XCTAssertEqual(outcome, .added)
        XCTAssertEqual(try ids("2026-12-03"), [try Counting.id(1)])
        let added = try XCTUnwrap(record("2026-12-03").commits.first)
        XCTAssertEqual(added.receivedAt, try Counting.time("2026-12-03T15:00:00Z"))
        XCTAssertEqual(added.landedAt, try Counting.time("2026-12-03T15:00:00Z"))
        XCTAssertEqual(added.branch, "main")
        XCTAssertEqual(added.accounts, [Counting.isaac])
        XCTAssertEqual(added.coAuthors, [])
        XCTAssertEqual(added.messageLine, "Fix the shield")
        XCTAssertTrue(state.gaps.isEmpty)
        XCTAssertTrue(github.asked("/repos/rmsy/old/commits").isEmpty)

        let asked = github.requests.count
        let again = try await run()
        XCTAssertEqual(again, .nothingToFill)
        XCTAssertEqual(github.requests.count, asked)
        XCTAssertEqual(try ids("2026-12-03"), [try Counting.id(1)])
    }

    func testAPushTimeFromGitHubWinsOverTheCommitTime() async throws {
        try await run()

        XCTAssertEqual(try ids("2026-12-04"), [try Counting.id(4)])
        XCTAssertTrue(try ids("2026-12-01").isEmpty)
        XCTAssertEqual(try record("2026-12-04").commits.first?.receivedAt, try Counting.time("2026-12-04T15:00:00Z"))
    }

    func testACommitPushedAfterTheHoleIsLeftToTheLog() async throws {
        try await run()

        for day in ["2026-12-08", "2026-12-10"] {
            XCTAssertFalse(try ids(day).contains(try Counting.id(3)), day)
        }
    }

    func testAClosedMissedDayStaysMissed() async throws {
        let close = DayClose(goal: 2, counted: 0, kind: .counting, closedAt: try Counting.time("2026-12-16T12:00:00Z"))
        let day = try Counting.day("2026-12-03")
        try store.write { try $0.write(.day(day), DayRecord(day: day, close: close)) }

        try await run()

        let filled = try record("2026-12-03")
        XCTAssertEqual(filled.commits.map(\.id), [try Counting.id(1)])
        XCTAssertEqual(filled.close, close)
        XCTAssertEqual(filled.close?.met, false)
    }

    func testACommitTheDeviceHasIsNotAddedAgain() async throws {
        // It came from the log with a later time: gap filling doesn't move it.
        let fromLog = try Counting.commit(1, receivedAt: Counting.time("2026-12-10T15:00:00Z"),
                                          landedAt: Counting.time("2026-12-10T15:00:00Z"))
        let day = try Counting.day("2026-12-10")
        try store.write { try $0.write(.day(day), DayRecord(day: day, commits: [fromLog])) }

        try await run()

        XCTAssertTrue(try ids("2026-12-03").isEmpty)
        XCTAssertEqual(try record("2026-12-10").commits, [fromLog])
    }

    func testCommitsFromBeforeTheAccountWasLinkedAreLeftOut() async throws {
        try store.update(.settings) { $0.accounts[0].linkedAt = try Counting.time("2026-12-04T00:00:00Z") }

        try await run()

        XCTAssertTrue(try ids("2026-12-03").isEmpty)
        XCTAssertEqual(try ids("2026-12-04"), [try Counting.id(4)])
        let query = try XCTUnwrap(github.asked("/repos/rmsy/shipped/commits").first?.url?.query)
        XCTAssertTrue(query.contains("since=2026-12-04T00:00:00Z"))
    }

    // MARK: Stopping quietly

    func testRateLimitedStopsUntilTheReset() async throws {
        github.answer("/repos/rmsy/shipped/commits", status: 403, #"{"message":"API rate limit exceeded"}"#,
                      headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1797462000"])
        let reset = Date(timeIntervalSince1970: 1_797_462_000)

        let outcome = try await run()
        XCTAssertEqual(outcome, .rateLimited(until: reset))
        XCTAssertEqual(state.rateLimitedUntil, reset)
        XCTAssertEqual(state.gaps.count, 1)

        let asked = github.requests.count
        let early = try await run(at: "2026-12-16T19:00:00Z")
        XCTAssertEqual(early, .rateLimited(until: reset))
        XCTAssertEqual(github.requests.count, asked)
    }

    func testARunCutShortGoesOnFromTheNextRepo() async throws {
        github.repos(of: 1, [("rmsy/shipped", false, "2026-12-16T00:00:00Z"),
                             ("rmsy/site", false, "2026-12-12T00:00:00Z")])
        github.answer("/repos/rmsy/site/commits", status: 429, "{}", headers: ["Retry-After": "60"])

        let first = try await run()
        XCTAssertEqual(first, .rateLimited(until: try Counting.time(now).addingTimeInterval(60)))
        XCTAssertEqual(try ids("2026-12-03"), [try Counting.id(1)])
        XCTAssertEqual(state.gaps.first?.done, ["\(Counting.isaac)/rmsy/shipped"])

        github.commits(in: "rmsy/site", [])
        let shippedReads = github.asked("/repos/rmsy/shipped/commits").count
        let second = try await run(at: "2026-12-16T18:05:00Z")
        XCTAssertEqual(second, .nothingNew)
        XCTAssertEqual(github.asked("/repos/rmsy/shipped/commits").count, shippedReads)
        XCTAssertTrue(state.gaps.isEmpty)
    }

    func testAnExpiredTokenStopsQuietlyAndKeepsTheHole() async throws {
        let outcome = try await run(token: expiredToken)

        XCTAssertEqual(outcome, .tokenStopped)
        XCTAssertEqual(state.gaps.count, 1)
        XCTAssertTrue(github.requests.isEmpty)
    }

    func testARevokedTokenStopsQuietlyAndKeepsTheHole() async throws {
        github.answer("/user/installations", status: 401, #"{"message":"Bad credentials"}"#)

        let outcome = try await run()

        XCTAssertEqual(outcome, .tokenStopped)
        XCTAssertEqual(state.gaps.count, 1)
    }

    func testNoTokenHereKeepsTheHole() async throws {
        let outcome = try await run(held: [])

        XCTAssertEqual(outcome, .noToken)
        XCTAssertEqual(state.gaps.count, 1)
        XCTAssertTrue(github.requests.isEmpty)
    }

    func testAHoleOlderThanTheLimitIsDropped() async throws {
        state.gaps = [BackfillState.Gap(start: try Counting.time("2025-01-01T00:00:00Z"),
                                        end: try Counting.time("2025-01-10T00:00:00Z"))]
        state.heardFrom = try Counting.time("2026-12-16T12:00:00Z")

        let outcome = try await run()

        XCTAssertEqual(outcome, .nothingToFill)
        XCTAssertTrue(state.gaps.isEmpty)
    }

    func testOneAccountsStoppedTokenLeavesTheOthersRead() async throws {
        try store.update(.settings) { $0.accounts.append(try Counting.account(Counting.work)) }
        github.installations([(1, "rmsy", false)])
        let outcome = try await run(held: [Counting.isaac, Counting.work]) { account in
            if account == Counting.work { throw TokenManagerError.notSignedIn }
            return "ghu_token"
        }

        XCTAssertEqual(outcome, .added)
        XCTAssertEqual(try ids("2026-12-03"), [try Counting.id(1)])
        // Kept for the account that wasn't read, with Isaac's repos done.
        XCTAssertEqual(state.gaps.count, 1)
        XCTAssertEqual(state.gaps.first?.done, ["\(Counting.isaac)/rmsy/shipped"])
    }

    func testADayFromANewerAppIsSkipped() async throws {
        let newer = fileURL(.day(try Counting.day("2026-12-10")))
        try FileManager.default.createDirectory(at: newer.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"format":99,"value":{}}"#.utf8).write(to: newer)

        let outcome = try await run()

        XCTAssertEqual(outcome, .added)
        XCTAssertEqual(try ids("2026-12-03"), [try Counting.id(1)])
    }

    // MARK: Message lines

    func testTheFirstLineIsKeptWithinTheContractsLimit() {
        XCTAssertEqual(GapFill.firstLine("Fix it\n\nBody"), "Fix it")
        XCTAssertNil(GapFill.firstLine("   \nBody"))
        XCTAssertNil(GapFill.firstLine(""))
        let long = String(repeating: "é", count: 60)
        XCTAssertEqual(GapFill.firstLine(long), String(repeating: "é", count: 50))
    }
}
