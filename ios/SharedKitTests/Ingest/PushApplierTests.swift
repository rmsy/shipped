// PushApplierTests.swift
import XCTest
@testable import SharedKit

/// `PushApplier.apply` over a store in a temporary folder, deciding the
/// lock with a fake shield.
final class PushApplierTests: IngestTestCase {
    func testAddsEachCommitToItsDayWithItsMessageAndCoAuthors() throws {
        let commit = try wire(1, at: "2026-12-16T15:00:00Z", accounts: [Counting.isaac, Counting.work],
                              coAuthors: [Counting.work], message: "Pair on the checklist")
        let applied = try push(PushPayload(commits: [commit]), at: "2026-12-16T15:00:05Z")

        XCTAssertEqual(applied, PushApplier.Applied(changed: true, needsCatchUp: false))
        let saved = try XCTUnwrap(record().commits.first)
        XCTAssertEqual(saved.id, commit.id)
        XCTAssertEqual(saved.messageLine, "Pair on the checklist")
        XCTAssertEqual(saved.coAuthors, [Counting.work])
        XCTAssertEqual(Set(saved.accounts), [Counting.isaac, Counting.work])
    }

    func testFilesACommitThatLandedLaterInBothDays() throws {
        var commit = try wire(1, at: "2026-12-15T15:00:00Z")
        commit.landedAt = try Counting.time("2026-12-16T15:00:00Z")
        try push(PushPayload(commits: [commit]), at: "2026-12-16T15:00:05Z")

        XCTAssertEqual(try record("2026-12-15").commits.map(\.id), [commit.id])
        XCTAssertEqual(try record("2026-12-16").commits.map(\.id), [commit.id])
    }

    func testTheSamePushTwiceChangesNothingTheSecondTime() throws {
        let payload = PushPayload(commits: [try wire(1, at: "2026-12-16T15:00:00Z")])
        try push(payload, at: "2026-12-16T15:00:05Z")
        let again = try push(payload, at: "2026-12-16T15:00:10Z")
        XCTAssertFalse(again.changed)
        XCTAssertEqual(try counted(), 1)
    }

    // MARK: The lock

    func testAPushForTheLastCommitUnlocks() throws {
        try push(PushPayload(commits: [try wire(1, at: "2026-12-16T15:00:00Z")]), at: "2026-12-16T15:00:05Z")
        XCTAssertEqual(shield.lastLocked, true)

        try push(PushPayload(commits: [try wire(2, at: "2026-12-16T16:00:00Z")]), at: "2026-12-16T16:00:05Z")
        XCTAssertEqual(shield.lastLocked, false)
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock?.reason, .goalMet)
    }

    func testAPushAfterTheGoalChangesNothing() throws {
        let first = try [wire(1, at: "2026-12-16T15:00:00Z"), wire(2, at: "2026-12-16T16:00:00Z")]
        try push(PushPayload(commits: first), at: "2026-12-16T16:00:05Z")
        let metAt = try record().goalMetAt
        XCTAssertEqual(metAt, try Counting.time("2026-12-16T16:00:00Z"))

        try push(PushPayload(commits: [try wire(3, at: "2026-12-16T17:00:00Z")]), at: "2026-12-16T17:00:05Z")
        XCTAssertEqual(shield.lastLocked, false)
        XCTAssertEqual(try record().goalMetAt, metAt, "the first time the goal was met stays")
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock?.reason, .goalMet)
    }

    // MARK: Asking for a catch-up

    func testATruncatedPayloadChangesNothingAndAsksForACatchUp() throws {
        let info: [AnyHashable: Any] = ["aps": ["content-available": 1],
                                        PushPayload.key: ["v": 1, "commits": [["id": "3f9a1c07be42"]]]]
        let applied = try push(userInfo: info, at: "2026-12-16T15:00:05Z")
        XCTAssertEqual(applied, PushApplier.Applied(changed: false, needsCatchUp: true))
        XCTAssertEqual(try store.dayKeys(), [])
        XCTAssertTrue(shield.applied.isEmpty, "nothing was decided from a payload it couldn't read")
    }

    func testAnUnknownVersionChangesNothingAndAsksForACatchUp() throws {
        let info = try userInfo(PushPayload(commits: [try wire(1, at: "2026-12-16T15:00:00Z")]))
        var object = try XCTUnwrap(info[PushPayload.key] as? [String: Any])
        object["v"] = 2
        let applied = try push(userInfo: ["aps": [:], PushPayload.key: object], at: "2026-12-16T15:00:05Z")
        XCTAssertEqual(applied, PushApplier.Applied(changed: false, needsCatchUp: true))
        XCTAssertEqual(try store.dayKeys(), [])
    }

    func testAPushWithoutAPayloadAsksForACatchUp() throws {
        let applied = try push(userInfo: ["aps": ["content-available": 1]], at: "2026-12-16T15:00:05Z")
        XCTAssertEqual(applied, PushApplier.Applied(changed: false, needsCatchUp: true))
    }

    func testMoreAddsWhatCameAndAsksForTheRest() throws {
        let applied = try push(PushPayload(commits: [try wire(1, at: "2026-12-16T15:00:00Z")], more: true),
                               at: "2026-12-16T15:00:05Z")
        XCTAssertEqual(applied, PushApplier.Applied(changed: true, needsCatchUp: true))
        XCTAssertEqual(try counted(), 1)
    }

    // MARK: Notices and accounts

    func testRecordsTheCommitsDidntCountNotice() throws {
        let notice = UncountedNotice(account: Counting.isaac, count: 2, emails: ["old@example.com"])
        let applied = try push(PushPayload(commits: [], uncounted: notice), at: "2026-12-16T15:00:05Z")
        XCTAssertTrue(applied.changed)
        let markers = try store.read(.deviceMarkers)
        XCTAssertEqual(markers.uncounted, notice)
        XCTAssertEqual(markers.uncountedReceivedAt, try Counting.time("2026-12-16T15:00:05Z"))
    }

    func testRecordsAnAccountTheAppIsInstalledNowhereFor() throws {
        let state = WireAccount(id: Counting.isaac, login: "rmsy", state: .appNotInstalled)
        try push(PushPayload(commits: [], accounts: [state]), at: "2026-12-16T15:00:05Z")
        XCTAssertEqual(try XCTUnwrap(account()).state, .appNotInstalled)
    }

    func testRecordsAnAccountThatNeedsReconnecting() throws {
        let state = WireAccount(id: Counting.isaac, login: "rmsy", state: .needsReconnect)
        try push(PushPayload(commits: [], accounts: [state]), at: "2026-12-16T15:00:05Z")
        let account = try XCTUnwrap(account())
        XCTAssertEqual(account.state, .needsReconnect)
        XCTAssertEqual(account.login, "rmsy")
        XCTAssertEqual(account.changedAt, try Counting.time("2026-12-16T15:00:05Z"))
    }

    func testARemovedAccountStaysRemovedAndAnUnknownOneIsIgnored() throws {
        let removed = WireAccount(id: Counting.isaac, login: "user406387", state: .removed)
        let stranger = WireAccount(id: 77, login: "someone", state: .active)
        try push(PushPayload(commits: [], accounts: [removed, stranger]), at: "2026-12-16T15:00:05Z")
        XCTAssertEqual(try account()?.removedAt, try Counting.time("2026-12-16T15:00:05Z"))
        XCTAssertNil(try account(77))

        let back = WireAccount(id: Counting.isaac, login: "user406387", state: .active)
        let applied = try push(PushPayload(commits: [], accounts: [back]), at: "2026-12-16T15:10:00Z")
        XCTAssertFalse(applied.changed)
        XCTAssertEqual(try account()?.removedAt, try Counting.time("2026-12-16T15:00:05Z"))
    }

    // MARK: Ended days

    /// More in `LateArrivalTests`.
    func testACommitReceivedInTimeForAClosedDayCountsOnIt() throws {
        var yesterday = try Lock.record("2026-12-15", commits: 1, at: "2026-12-15T15:00:00Z")
        // A close from before it recorded its day end.
        yesterday.close = DayClose(goal: 2, counted: 1, kind: .counting, closedAt: try Counting.time("2026-12-16T10:00:00Z"))
        try store.write { try $0.write(.day(yesterday.day), yesterday) }

        try push(PushPayload(commits: [try wire(9, at: "2026-12-15T20:00:00Z")]), at: "2026-12-16T15:00:05Z")

        let saved = try record("2026-12-15")
        XCTAssertEqual(saved.commits.count, 2)
        XCTAssertEqual(saved.close?.counted, 2)
        XCTAssertEqual(saved.close?.closedAt, yesterday.close?.closedAt)
        XCTAssertEqual(saved.goalMetAt, try Counting.time("2026-12-15T20:00:00Z"))
        XCTAssertEqual(try counted("2026-12-15"), 2, "an ended day answers from its close")
    }
}
