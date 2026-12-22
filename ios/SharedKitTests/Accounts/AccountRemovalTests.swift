// AccountRemovalTests.swift
import XCTest
@testable import SharedKit

/// Removing a linked account asks nothing, deletes its key and token, and
/// leaves history and today's count as they were.
final class AccountRemovalTests: IngestTestCase {
    private var keys: FakeLinkKeys!
    private var tokens: FakeTokens!
    private var removed: Calls<GitHubUserID>!

    override func setUpWithError() throws {
        try super.setUpWithError()
        keys = FakeLinkKeys([Counting.isaac: try key("a")])
        tokens = FakeTokens()
        try tokens.give(Counting.isaac)
        removed = Calls()
    }

    private func remove(at time: String, error: Error? = nil) async throws -> AccountRemoval.Outcome {
        let removal = AccountRemoval(remove: { [removed] account, key, removedAt in
            XCTAssertNil(removedAt, "a removal made now always deletes")
            XCTAssertEqual(key.rawValue, String(repeating: "a", count: 43))
            removed?.record(account)
            if let error { throw error }
        }, keys: keys, tokens: tokens, store: store)
        return await removal.run(Counting.isaac, now: try Counting.time(time))
    }

    func testRemovingDeletesTheKeyTheTokenAndMarksTheAccountRemoved() async throws {
        let outcome = try await remove(at: "2026-12-16T15:00:00Z")

        XCTAssertEqual(outcome, .removed)
        XCTAssertEqual(removed.requests, [Counting.isaac])
        XCTAssertNil(try keys.key(for: Counting.isaac))
        XCTAssertEqual(try tokens.accounts(), [])
        XCTAssertEqual(try account()?.removedAt, try Counting.time("2026-12-16T15:00:00Z"))
    }

    func testHistoryAndTodaysCountStay() async throws {
        try push(PushPayload(commits: [wire(1, at: "2026-12-15T15:00:00Z"), wire(2, at: "2026-12-16T13:00:00Z")]),
                 at: "2026-12-16T13:00:01Z")
        let yesterday = try record("2026-12-15"), today = try record()
        XCTAssertEqual(try counted(), 1)

        _ = try await remove(at: "2026-12-16T15:00:00Z")

        XCTAssertEqual(try record("2026-12-15"), yesterday)
        XCTAssertEqual(try record(), today)
        XCTAssertEqual(try counted("2026-12-15"), 1)
        XCTAssertEqual(try counted(), 1, "a commit counts if its account was linked when it arrived")
    }

    func testNoAnswerChangesNothing() async throws {
        let settings = try store.read(.settings)

        let outcome = try await remove(at: "2026-12-16T15:00:00Z", error: WorkerError.unreachable)

        XCTAssertEqual(outcome, .failed(.unreachable))
        XCTAssertNotNil(try keys.key(for: Counting.isaac))
        XCTAssertEqual(try tokens.accounts(), [Counting.isaac])
        XCTAssertEqual(try store.read(.settings), settings)
    }

    func testAnAccountTheWorkerNoLongerKnowsIsRemovedHere() async throws {
        let outcome = try await remove(at: "2026-12-16T15:00:00Z",
                                       error: WorkerError.worker(ErrorBody(code: .badLinkKey), status: 401))
        XCTAssertEqual(outcome, .removed)
        XCTAssertNotNil(try account()?.removedAt)
    }

    func testWithoutAKeyHereTheRemovalIsLocal() async throws {
        try keys.delete(for: Counting.isaac)

        let outcome = try await remove(at: "2026-12-16T15:00:00Z")

        XCTAssertEqual(outcome, .removed)
        XCTAssertTrue(removed.requests.isEmpty)
        XCTAssertNotNil(try account()?.removedAt)
    }

    func testAnUnreadableKeychainChangesNothing() async throws {
        keys.readError = KeychainError.unexpectedStatus(-25308)

        let outcome = try await remove(at: "2026-12-16T15:00:00Z")

        XCTAssertEqual(outcome, .keychainUnavailable)
        XCTAssertTrue(removed.requests.isEmpty)
        XCTAssertNil(try account()?.removedAt)
        keys.readError = nil
        XCTAssertNotNil(try keys.key(for: Counting.isaac), "the key stays")
    }
}
