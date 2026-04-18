// EventApplierTests.swift
import XCTest
@testable import SharedKit

final class EventApplierTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func pushEvent(delta: Int,
                           id: String = "evt-1",
                           org: String = "acme",
                           repo: String = "acme/widget",
                           actor: String = "alice",
                           author: String = "alice") -> EventDescriptor {
        EventDescriptor(id: id, kind: .push, org: org, repo: repo, actor: actor, author: author, delta: delta, at: now)
    }

    func testPushDeltaIncrementsCommits() {
        var progress = DailyProgress(date: now)
        let goal = Goal(commits: 5, combiner: .all)
        let ev = pushEvent(delta: 3)
        _ = EventApplier.apply(ev, goal: goal, filter: .empty, progress: &progress, userLogin: "alice", now: now)
        XCTAssertEqual(progress.commits, 3)
    }

    func testPrClosedByNonUserIsDropped() {
        var progress = DailyProgress(date: now)
        let goal = Goal(prsClosed: 1, combiner: .all)
        let ev = EventDescriptor(id: "pr-1", kind: .prClosed, org: "acme", repo: "acme/widget",
                                 actor: "bob", author: "alice", merged: true, delta: 1, at: now)
        _ = EventApplier.apply(ev, goal: goal, filter: .empty, progress: &progress, userLogin: "alice", now: now)
        XCTAssertEqual(progress.prsClosed, 0)
    }

    func testExcludedOrgIsDropped() {
        var progress = DailyProgress(date: now)
        let goal = Goal(commits: 1, combiner: .all)
        let filter = Filter(excludeOrgs: ["acme"])
        let ev = pushEvent(delta: 2)
        _ = EventApplier.apply(ev, goal: goal, filter: filter, progress: &progress, userLogin: "alice", now: now)
        XCTAssertEqual(progress.commits, 0)
    }

    func testAlreadyUnlockedStaysUnlockedNotNewly() {
        var progress = DailyProgress(date: now, commits: 5, unlockedAt: now.addingTimeInterval(-60))
        let goal = Goal(commits: 1, combiner: .all)
        let ev = pushEvent(delta: 1)
        let newly = EventApplier.apply(ev, goal: goal, filter: .empty, progress: &progress, userLogin: "alice", now: now)
        XCTAssertFalse(newly)
        XCTAssertNotNil(progress.unlockedAt)
    }

    func testNewlyUnlockedReturnsTrue() {
        var progress = DailyProgress(date: now)
        let goal = Goal(commits: 1, combiner: .all)
        let ev = pushEvent(delta: 1)
        let newly = EventApplier.apply(ev, goal: goal, filter: .empty, progress: &progress, userLogin: "alice", now: now)
        XCTAssertTrue(newly)
        XCTAssertEqual(progress.unlockedAt, now)
    }

    func testIssueClosedByActorMatchIncrements() {
        var progress = DailyProgress(date: now)
        let goal = Goal(issuesClosed: 1, combiner: .all)
        let ev = EventDescriptor(id: "is-1", kind: .issueClosed, org: "acme", repo: "acme/widget",
                                 actor: "alice", author: "alice", delta: 1, at: now)
        _ = EventApplier.apply(ev, goal: goal, filter: .empty, progress: &progress, userLogin: "alice", now: now)
        XCTAssertEqual(progress.issuesClosed, 1)
    }

    func testAttributionCanBeRelaxed() {
        var progress = DailyProgress(date: now)
        let goal = Goal(prsClosed: 1, combiner: .all)
        let ev = EventDescriptor(id: "pr-2", kind: .prClosed, org: "acme", repo: "acme/widget",
                                 actor: "bob", author: "alice", merged: true, delta: 1, at: now)
        let cfg = EventAttributionConfig(prClosedRequiresActorMatch: false)
        _ = EventApplier.apply(ev, goal: goal, filter: .empty, progress: &progress, userLogin: "alice", config: cfg, now: now)
        XCTAssertEqual(progress.prsClosed, 1)
    }
}
