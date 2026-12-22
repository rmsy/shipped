// CatchUpTests.swift
import XCTest
@testable import SharedKit

/// `CatchUp.run` over a store in a temporary folder, with a fake log, and
/// how it and a push take in the same commit.
final class CatchUpTests: IngestTestCase {
    func testAddsTheLogsCommitsAndKeepsItsPlace() async throws {
        let answer = try log([wire(1, at: "2026-12-16T15:00:00Z", message: nil)], asOf: "2026-12-16T18:00:00Z")
        let outcome = try await catchUp(at: "2026-12-16T18:00:01Z", answer: answer)

        XCTAssertEqual(outcome, .added)
        XCTAssertEqual(try counted(), 1)
        let markers = try store.read(.deviceMarkers)
        XCTAssertEqual(markers.logAsOf, try Counting.time("2026-12-16T18:00:00Z"))
        XCTAssertEqual(markers.lastCatchUpAt, try Counting.time("2026-12-16T18:00:01Z"))
    }

    func testNothingNewChangesOnlyItsBookkeeping() async throws {
        let outcome = try await catchUp(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(outcome, .nothingNew)
        XCTAssertEqual(try store.dayKeys(), [])
    }

    // MARK: One commit, two paths

    func testTheSameCommitByPushThenCatchUpCountsOnce() async throws {
        let commit = try wire(1, at: "2026-12-16T15:00:00Z", accounts: [Counting.isaac, Counting.work],
                              coAuthors: [Counting.work], message: "Pair")
        try push(PushPayload(commits: [commit]), at: "2026-12-16T15:00:05Z")
        var logged = commit
        logged.message = nil
        let outcome = try await catchUp(at: "2026-12-16T18:00:00Z",
                                        answer: log([logged], asOf: "2026-12-16T18:00:00Z"))

        XCTAssertEqual(outcome, .nothingNew)
        XCTAssertEqual(try counted(), 1)
        let saved = try XCTUnwrap(record().commits.first)
        XCTAssertEqual(saved.coAuthors, [Counting.work])
        XCTAssertEqual(saved.messageLine, "Pair", "the log has no message; the push's stays")
    }

    func testTheSameCommitByCatchUpThenPushCountsOnce() async throws {
        let commit = try wire(1, at: "2026-12-16T15:00:00Z", accounts: [Counting.isaac, Counting.work],
                              coAuthors: [Counting.work])
        try await catchUp(at: "2026-12-16T18:00:00Z", answer: log([commit], asOf: "2026-12-16T18:00:00Z"))
        var pushed = commit
        pushed.message = "Pair"
        try push(PushPayload(commits: [pushed]), at: "2026-12-16T18:00:05Z")

        XCTAssertEqual(try counted(), 1)
        let saved = try XCTUnwrap(record().commits.first)
        XCTAssertEqual(saved.coAuthors, [Counting.work])
        XCTAssertEqual(saved.messageLine, "Pair")
    }

    func testACoAuthoredCommitStillCountsOnlyAsACoAuthorBothWays() async throws {
        try store.update(.settings) { $0.coAuthored = Counting.stamped(false) }
        let commit = try wire(1, at: "2026-12-16T15:00:00Z", accounts: [Counting.isaac], coAuthors: [Counting.isaac])
        try push(PushPayload(commits: [commit]), at: "2026-12-16T15:00:05Z")
        try await catchUp(at: "2026-12-16T18:00:00Z", answer: log([commit], asOf: "2026-12-16T18:00:00Z"))
        XCTAssertEqual(try record().commits.first?.coAuthors, [Counting.isaac])
        XCTAssertEqual(try counted(), 0, "co-authored commits are off")
    }

    // MARK: Only ever adds

    /// #49: the 0.1 re-check overwrote the count a push had raised.
    func testACatchUpNeverLowersACount_regression49() async throws {
        let pushed = try [wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:30:00Z", weight: 3)]
        try push(PushPayload(commits: pushed), at: "2026-12-16T15:30:05Z")
        XCTAssertEqual(try counted(), 4)

        // The log knows only the first commit, and an older weight for the
        // second.
        let stale = try [wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T15:30:00Z", weight: 1)]
        try await catchUp(at: "2026-12-16T18:00:00Z", answer: log(stale, asOf: "2026-12-16T18:00:00Z"))
        try await catchUp(at: "2026-12-16T18:05:00Z", answer: log([], asOf: "2026-12-16T18:05:00Z"))

        XCTAssertEqual(try counted(), 4)
        XCTAssertEqual(try record().commits.map(\.weight), [1, 3])
    }

    func testARisingWeightFromTheLogIsKept() async throws {
        try push(PushPayload(commits: [try wire(1, at: "2026-12-16T15:00:00Z")]), at: "2026-12-16T15:00:05Z")
        try await catchUp(at: "2026-12-16T18:00:00Z",
                          answer: log([wire(1, at: "2026-12-16T15:00:00Z", weight: 4)], asOf: "2026-12-16T18:00:00Z"))
        XCTAssertEqual(try counted(), 4)
    }

    // MARK: Killed while saving

    /// The next catch-up asks only from the saved position, so the position
    /// is never on disk without every commit it covers.
    func testACatchUpKilledWhileSavingNeverSkipsACommit() async throws {
        let old = try Counting.time("2026-12-16T09:00:00Z"), new = try Counting.time("2026-12-16T18:00:00Z")
        try await catchUp(at: "2026-12-16T09:00:01Z", answer: log([], asOf: "2026-12-16T09:00:00Z"))
        // One commit on December 15, one on December 16.
        let answer = try log([wire(1, at: "2026-12-16T09:30:00Z"), wire(2, at: "2026-12-16T15:00:00Z")],
                             asOf: "2026-12-16T18:00:00Z")
        let filed = try ["2026-12-15": [Counting.id(1)], "2026-12-16": [Counting.id(2)]]

        var positions: Set<Date?> = []
        try await killedAtEachStep({ dying in
            store = dying
            try await catchUp(at: "2026-12-16T18:00:01Z", answer: answer)
        }, check: { next, step in
            store = next
            let position = try next.read(.deviceMarkers).logAsOf
            positions.insert(position)
            if position == new {
                for (day, ids) in filed {
                    XCTAssertEqual(try record(day).commits.map(\.id), ids, "\(day), killed before step \(step)")
                }
            } else {
                XCTAssertEqual(position, old, "killed before step \(step)")
            }
        })
        XCTAssertEqual(positions, [old, new], "some kills come before the save, and some after")
    }

    // MARK: When it asks

    func testSkipsWithinAMinuteOfTheLastUnlessForced() async throws {
        let asked = Asked()
        try await catchUp(at: "2026-12-16T18:00:00Z", asked: asked)
        let skipped = try await catchUp(at: "2026-12-16T18:00:59Z", asked: asked)
        XCTAssertEqual(skipped, .skipped)
        XCTAssertEqual(asked.calls.count, 1)

        try await catchUp(at: "2026-12-16T18:00:59Z", force: true, asked: asked)
        try await catchUp(at: "2026-12-16T18:02:00Z", asked: asked)
        XCTAssertEqual(asked.calls.count, 3)
    }

    func testAsksForAllSevenDaysFirstThenSinceTheLastAnswer() async throws {
        let asked = Asked()
        try await catchUp(at: "2026-12-16T18:00:00Z", answer: log([], asOf: "2026-12-16T17:59:58Z"), asked: asked)
        try await catchUp(at: "2026-12-16T18:05:00Z", asked: asked)

        XCTAssertNil(asked.calls[0].since)
        XCTAssertEqual(asked.calls[1].since, try Counting.time("2026-12-16T17:59:58Z"))
        XCTAssertEqual(asked.calls[1].keys, [try key("a")])
    }

    func testAsksForAllSevenDaysAgainWhenAnAccountLinkedSince() async throws {
        let asked = Asked()
        try await catchUp(at: "2026-12-16T18:00:00Z", asked: asked)
        let linked = try Counting.time("2026-12-16T18:01:00Z")
        try store.update(.settings) { settings in
            settings.accounts.append(LinkedAccount(id: Counting.work, login: "work", linkedAt: linked, changedAt: linked))
        }
        let keys = try [Counting.isaac: key("a"), Counting.work: key("b")]
        let answer = try log([], asOf: "2026-12-16T18:05:00Z",
                             accounts: [isaacAccount, WireAccount(id: Counting.work, login: "work", state: .active)])
        try await catchUp(at: "2026-12-16T18:05:00Z", answer: answer, keys: keys, asked: asked)

        XCTAssertNil(asked.calls[1].since)
        XCTAssertEqual(asked.calls[1].keys, try [key("a"), key("b")])
    }

    func testPresentsNoKeyForARemovedAccountAndAsksNothingWithoutKeys() async throws {
        let asked = Asked()
        let none = try await catchUp(at: "2026-12-16T18:00:00Z", keys: [:], asked: asked)
        XCTAssertEqual(none, .notAsked)

        try store.update(.settings) { $0.accounts[0].removedAt = self.t0 }
        let removed = try await catchUp(at: "2026-12-16T18:05:00Z", asked: asked)
        XCTAssertEqual(removed, .notAsked)
        XCTAssertTrue(asked.calls.isEmpty)
    }

    // MARK: Failures

    func testOfflineDoesNothingQuietly() async throws {
        let outcome = try await catchUp(at: "2026-12-16T18:00:00Z", error: WorkerError.unreachable)
        XCTAssertEqual(outcome, .offline)
        XCTAssertNil(try store.read(.deviceMarkers).lastCatchUpAt, "the next try isn't held back")
        XCTAssertEqual(try account()?.state, .active)
    }

    func testARefusedLinkKeyMarksTheAccountAsNeedingReconnecting() async throws {
        let linked = try Counting.time("2026-01-01T00:00:00Z")
        try store.update(.settings) { settings in
            settings.accounts.append(LinkedAccount(id: Counting.work, login: "work", linkedAt: linked, changedAt: linked))
        }
        let keys = try [Counting.isaac: key("a"), Counting.work: key("b")]
        let outcome = try await catchUp(at: "2026-12-16T18:00:00Z", answer: log([], asOf: "2026-12-16T18:00:00Z"),
                                        keys: keys)

        XCTAssertEqual(outcome, .added)
        XCTAssertEqual(try account(Counting.work)?.state, .needsReconnect)
        XCTAssertEqual(try account()?.state, .active)
    }

    func testARefusedAccountKeepsTheCursorSoItsRowsComeBack() async throws {
        let linked = try Counting.time("2026-01-01T00:00:00Z")
        try store.update(.settings) { settings in
            settings.accounts.append(LinkedAccount(id: Counting.work, login: "work", linkedAt: linked, changedAt: linked))
        }
        let keys = try [Counting.isaac: key("a"), Counting.work: key("b")]
        let both = [isaacAccount, WireAccount(id: Counting.work, login: "work", state: .active)]
        let asked = Asked()
        try await catchUp(at: "2026-12-16T17:00:00Z", answer: log([], asOf: "2026-12-16T17:00:00Z", accounts: both),
                          keys: keys, asked: asked)
        try await catchUp(at: "2026-12-16T18:00:00Z", answer: log([], asOf: "2026-12-16T18:00:00Z"),
                          keys: keys, asked: asked)
        try await catchUp(at: "2026-12-16T19:00:00Z", answer: log([], asOf: "2026-12-16T19:00:00Z", accounts: both),
                          keys: keys, asked: asked)

        let since = asked.calls.map(\.since)
        XCTAssertEqual(since, [nil, try Counting.time("2026-12-16T17:00:00Z"), try Counting.time("2026-12-16T17:00:00Z")])
        XCTAssertEqual(try account(Counting.work)?.state, .active)
        XCTAssertEqual(try store.read(.deviceMarkers).logAsOf, try Counting.time("2026-12-16T19:00:00Z"))
    }

    func testEveryKeyRefusedMarksEveryAccount() async throws {
        let refused = WorkerError.worker(ErrorBody(code: .badLinkKey), status: 401)
        let outcome = try await catchUp(at: "2026-12-16T18:00:00Z", error: refused)
        XCTAssertEqual(outcome, .added)
        XCTAssertEqual(try account()?.state, .needsReconnect)
    }

    func testAnAccountThatWorksAgainIsActive() async throws {
        try store.update(.settings) { $0.accounts[0].state = .needsReconnect }
        try await catchUp(at: "2026-12-16T18:00:00Z")
        XCTAssertEqual(try account()?.state, .active)
    }

    func testAnyOtherWorkerErrorThrowsAndChangesNothing() async throws {
        let failure = WorkerError.worker(ErrorBody(code: .internal), status: 500)
        do {
            try await catchUp(at: "2026-12-16T18:00:00Z", error: failure)
            XCTFail("expected the error")
        } catch let error as WorkerError {
            XCTAssertEqual(error, failure)
        }
        XCTAssertNil(try store.read(.deviceMarkers).lastCatchUpAt)
    }
}
