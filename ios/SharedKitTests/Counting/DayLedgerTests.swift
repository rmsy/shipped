// DayLedgerTests.swift
import XCTest
@testable import SharedKit

final class DayLedgerTests: XCTestCase {
    private func emptyDay() throws -> DayRecord { DayRecord(day: try Counting.day("2026-12-15")) }

    func testAddingIsAUnionByCommitIDInIDOrder() throws {
        let noon = try Counting.time("2026-12-15T18:00:00Z")
        let one = try Counting.direct(2, at: noon)
        let two = try Counting.direct(1, at: noon)
        let three = try Counting.direct(3, at: noon)
        let first = DayLedger.adding([one, two], to: try emptyDay())
        let second = DayLedger.adding([three, one], to: first)
        XCTAssertEqual(second.commits.map(\.id), [two.id, one.id, three.id])
    }

    func testAddingTheSameRecordTwiceChangesNothing() throws {
        let commit = try Counting.commit(1, branch: "fix/23", accounts: [Counting.work, Counting.isaac],
                                         receivedAt: try Counting.time("2026-12-15T18:00:00Z"), landedAt: nil)
        let once = DayLedger.adding([commit], to: try emptyDay())
        XCTAssertEqual(DayLedger.adding([commit], to: once), once)
        XCTAssertEqual(DayLedger.adding([commit, commit], to: try emptyDay()), once)
        XCTAssertEqual(DayLedger.adding([], to: once), once)
    }

    func testKeepsTheHigherWeight() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let push = try Counting.direct(1, at: time)
        let squash = try Counting.direct(1, at: time, weight: 8, isSquash: true)
        for order in [[push, squash], [squash, push]] {
            var day = try emptyDay()
            for commit in order { day = DayLedger.adding([commit], to: day) }
            XCTAssertEqual(day.commits.count, 1)
            XCTAssertEqual(day.commits.first?.weight, 8)
            XCTAssertEqual(day.commits.first?.isSquash, true)
        }
    }

    func testKeepsBothArrivalTimes() throws {
        let pushed = try Counting.time("2026-12-15T18:00:00Z")
        let landed = try Counting.time("2026-12-17T18:00:00Z")
        let onBranch = try Counting.commit(1, branch: "fix/23", receivedAt: pushed, landedAt: nil)
        // The merge brings it to the default branch, reported as a second
        // arrival with both times.
        let merged = try Counting.commit(1, branch: "main", receivedAt: pushed, landedAt: landed)
        let day = DayLedger.adding([merged], to: DayLedger.adding([onBranch], to: try emptyDay()))
        let commit = try XCTUnwrap(day.commits.first)
        XCTAssertEqual(commit.receivedAt, pushed)
        XCTAssertEqual(commit.landedAt, landed)
        XCTAssertEqual(commit.branch, "fix/23", "the branch it first arrived on")
    }

    func testKeepsTheEarliestOfEachTime() throws {
        let early = try Counting.time("2026-12-15T18:00:00Z")
        let late = try Counting.time("2026-12-15T19:00:00Z")
        let a = try Counting.commit(1, receivedAt: late, landedAt: early)
        let b = try Counting.commit(1, receivedAt: early, landedAt: late)
        let commit = try XCTUnwrap(DayLedger.adding([a, b], to: try emptyDay()).commits.first)
        XCTAssertEqual(commit.receivedAt, early)
        XCTAssertEqual(commit.landedAt, early)
    }

    func testOneCommitUnderTwoAccountsIsOneRecord() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let mine = try Counting.direct(1, accounts: [Counting.isaac], at: time)
        let work = try Counting.direct(1, accounts: [Counting.work], at: time)
        let day = DayLedger.adding([mine, work], to: try emptyDay())
        XCTAssertEqual(day.commits.count, 1)
        XCTAssertEqual(day.commits.first?.accounts, [Counting.work, Counting.isaac].sorted())
    }

    func testNeverRemovesAndLeavesTheCloseAlone() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let close = DayClose(goal: 3, counted: 1, kind: .counting, closedAt: try Counting.time("2026-12-16T10:00:00Z"))
        var closed = try emptyDay()
        closed.commits = [try Counting.direct(1, at: time)]
        closed.goalMetAt = time
        closed.close = close
        let late = DayLedger.adding([try Counting.direct(2, at: time)], to: closed)
        XCTAssertEqual(late.commits.count, 2)
        XCTAssertEqual(late.close, close)
        XCTAssertEqual(late.goalMetAt, time)
    }

    func testTheDaysACommitBelongsIn() throws {
        let chicago = try Counting.chicago()
        let pushed = try Counting.time("2026-12-15T18:00:00Z")
        let landed = try Counting.time("2026-12-17T18:00:00Z")
        let merged = try Counting.commit(1, branch: "fix/23", receivedAt: pushed, landedAt: landed)
        XCTAssertEqual(try DayLedger.days(for: merged, dayEnd: .fourAM, timeZone: chicago),
                       [try Counting.day("2026-12-15"), try Counting.day("2026-12-17")])
        let direct = try Counting.direct(2, at: pushed)
        XCTAssertEqual(try DayLedger.days(for: direct, dayEnd: .fourAM, timeZone: chicago),
                       [try Counting.day("2026-12-15")])
        let unmerged = try Counting.commit(3, branch: "fix/23", receivedAt: pushed, landedAt: nil)
        XCTAssertEqual(try DayLedger.days(for: unmerged, dayEnd: .fourAM, timeZone: chicago),
                       [try Counting.day("2026-12-15")])
    }

    func testFilingAddsACommitToEveryDayItBelongsIn() throws {
        let chicago = try Counting.chicago()
        let pushed = try Counting.time("2026-12-15T18:00:00Z")
        let landed = try Counting.time("2026-12-17T18:00:00Z")
        let earlier = try Counting.direct(2, at: pushed)
        var closedDay = DayLedger.adding([earlier], to: try emptyDay())
        closedDay.close = DayClose(goal: 1, counted: 1, kind: .counting, closedAt: landed)
        let stored = [try Counting.day("2026-12-15"): closedDay]
        let merged = try Counting.commit(1, branch: "fix/23", receivedAt: pushed, landedAt: landed)

        let filed = DayLedger.filing([merged], dayEnd: .fourAM, timeZone: chicago) { stored[$0] }
        let pushDay = try XCTUnwrap(filed[try Counting.day("2026-12-15")])
        XCTAssertEqual(pushDay.commits.map(\.id), [merged.id, earlier.id])
        XCTAssertEqual(pushDay.close, closedDay.close, "the stored record, not a new one")
        XCTAssertEqual(filed[try Counting.day("2026-12-17")]?.commits.map(\.id), [merged.id])
        XCTAssertEqual(filed.count, 2)
    }

    func testFilingLeavesOutACommitOutsideTheCalendar() throws {
        let good = try Counting.direct(1, at: try Counting.time("2026-12-15T18:00:00Z"))
        let bad = try Counting.direct(2, at: Date(timeIntervalSince1970: 1e300))
        let filed = DayLedger.filing([bad, good], dayEnd: .fourAM, timeZone: try Counting.chicago()) { _ in nil }
        XCTAssertEqual(filed.values.flatMap(\.commits).map(\.id), [good.id])
    }

    func testFilingAgainAfterTheDayEndChangesMovesACommitToItsNewDay() throws {
        let chicago = try Counting.chicago()
        // 2:30 AM CST on December 16: December 15's day with a 4:00 AM day end.
        let commit = try Counting.direct(1, at: try Counting.time("2026-12-16T08:30:00Z"))
        let before = DayLedger.filing([commit], dayEnd: .fourAM, timeZone: chicago) { _ in nil }
        XCTAssertEqual(Array(before.keys), [try Counting.day("2026-12-15")])

        let twoAM = try XCTUnwrap(DayEnd(minutesAfterMidnight: 120))
        var after = before
        after.merge(DayLedger.filing(before.values.flatMap(\.commits), dayEnd: twoAM,
                                     timeZone: chicago) { before[$0] }) { $1 }
        let today = try XCTUnwrap(after[try Counting.day("2026-12-16")])
        var settings = try Counting.settings()
        settings.dayEnd = Counting.stamped(twoAM)
        XCTAssertEqual(try DayProgress.counted(today, settings: settings, timeZone: chicago), 1)
        let yesterday = try XCTUnwrap(after[try Counting.day("2026-12-15")])
        XCTAssertEqual(yesterday.commits.count, 1, "nothing is removed")
        XCTAssertEqual(try DayProgress.counted(yesterday, settings: settings, timeZone: chicago), 0)
    }

    func testACommitInAForkAndItsUpstreamTakesTheRepoItLandedIn() throws {
        let pushed = try Counting.time("2026-12-15T18:00:00Z")
        let landed = try Counting.time("2026-12-17T18:00:00Z")
        let fork = try Counting.commit(1, repo: "rmsy/proj", branch: "fix/23", receivedAt: pushed, landedAt: nil)
        let upstream = try Counting.commit(1, repo: "acme-co/proj", branch: "main",
                                           receivedAt: landed, landedAt: landed)
        for order in [[fork, upstream], [upstream, fork]] {
            let commit = try XCTUnwrap(DayLedger.adding(order, to: try emptyDay()).commits.first)
            XCTAssertEqual(commit.repo, "acme-co/proj")
            XCTAssertEqual(commit.receivedAt, pushed, "first pushed anywhere")
            XCTAssertEqual(commit.landedAt, landed)
        }
    }

    func testCoAuthorsMergeAsAUnionInAnyOrder() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        func version(_ accounts: [GitHubUserID], _ coAuthors: [GitHubUserID]?) throws -> CommitRecord {
            try Counting.direct(1, accounts: accounts, coAuthors: coAuthors, at: time)
        }
        // From before the field, and two that say.
        let old = try version([Counting.isaac], nil)
        let work = try version([Counting.work], [])
        let pair = try version([Counting.isaac], [Counting.isaac])
        let orders = [[old, work, pair], [work, pair, old], [pair, old, work], [old, pair, work]]
        for order in orders {
            var day = try emptyDay()
            for version in order { day = DayLedger.adding([version], to: day) }
            let commit = try XCTUnwrap(day.commits.first)
            XCTAssertEqual(commit.accounts, [Counting.isaac, Counting.work].sorted())
            XCTAssertEqual(commit.coAuthors, [Counting.isaac])
        }
        XCTAssertNil(DayLedger.adding([old, old], to: try emptyDay()).commits.first?.coAuthors)
        XCTAssertEqual(DayLedger.adding([old, work], to: try emptyDay()).commits.first?.coAuthors, [])
    }

    func testRefilingMovesCommitsBetweenTheDaysGivenOnly() throws {
        let chicago = try Counting.chicago()
        let twoAM = try Counting.dayEnd(120)
        // By a 4:00 AM day end, 2:30 AM on the 16th is December 15's; 9:00
        // AM on the 15th stays there; 3:00 AM on the 15th is December 14's
        // by both.
        let moving = try Counting.direct(1, at: try Counting.time("2026-12-16T08:30:00Z"))
        let staying = try Counting.direct(2, at: try Counting.time("2026-12-15T15:00:00Z"))
        let early = try Counting.direct(3, at: try Counting.time("2026-12-15T09:00:00Z"))
        let fifteenth = DayLedger.adding([moving, staying, early], to: DayRecord(day: try Counting.day("2026-12-15")))
        let sixteenth = DayRecord(day: try Counting.day("2026-12-16"))

        let refiled = DayLedger.refiling([fifteenth, sixteenth], dayEnd: twoAM, timeZone: chicago)
        XCTAssertEqual(refiled.map(\.day), [fifteenth.day, sixteenth.day])
        XCTAssertEqual(refiled[0], fifteenth, "nothing is removed")
        XCTAssertEqual(refiled[1].commits.map(\.id), [moving.id])
        // December 14 wasn't given: the commit stays where it was.
        XCTAssertEqual(DayLedger.refiling(refiled, dayEnd: twoAM, timeZone: chicago), refiled)
    }
}
