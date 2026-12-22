// RecapContentTests.swift
import XCTest
import SharedKit
@testable import Shipped

final class RecapContentTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .current
    private let start = Date(timeIntervalSince1970: 1_797_500_000)

    private func commit(_ index: Int, repo: String = "mona/app", message: String? = "Fix it",
                        weight: Int = 1) -> CommitRecord {
        CommitRecord(
            id: CommitID(rawValue: String(format: "%012x", index))!,
            repo: repo, branch: "main", defaultBranch: "main", accounts: [1],
            receivedAt: start.addingTimeInterval(Double(index) * 60),
            weight: weight, messageLine: message
        )
    }

    private func content(_ fixture: Fixture, firstWeekday: Weekday = .monday) throws -> RecapContent {
        let snapshot = fixture.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        return try content(days: snapshot.days, settings: snapshot.settings, firstWeekday: firstWeekday)
    }

    private func content(days: [DayRecord], settings: UserSettings, firstWeekday: Weekday) throws -> RecapContent {
        let today = try XCTUnwrap(days.last)
        return RecapContent.make(today: today, days: days, settings: settings, counted: nil,
                                 appsOpenUntil: nil, timeZone: zone, firstWeekday: firstWeekday)
    }

    // MARK: Lines

    func testUpToTwentyCommitsShowOneByOneOldestFirst() {
        let commits = (0..<20).reversed().map { commit($0, message: "Commit \($0)") }
        let lines = RecapContent.lines(for: commits)
        XCTAssertEqual(lines.count, 20)
        XCTAssertEqual(lines.first?.kind, .commit(repo: "mona/app", message: "Commit 0"))
        XCTAssertEqual(lines.last?.kind, .commit(repo: "mona/app", message: "Commit 19"))
        XCTAssertEqual(lines.map(\.id), Array(0..<20))
    }

    func testACommitWithNoMessageShowsItsRepoOnly() {
        let lines = RecapContent.lines(for: [commit(0, message: nil), commit(1, message: "  \n")])
        XCTAssertEqual(lines.map(\.kind), [
            .commit(repo: "mona/app", message: nil),
            .commit(repo: "mona/app", message: nil),
        ])
    }

    func testThirtyInOneRepoShowTheLatestAndTheRest() {
        let lines = RecapContent.lines(for: (0..<30).map { commit($0, message: "Commit \($0)") })
        XCTAssertEqual(lines.count, 20)
        XCTAssertEqual(lines.first?.kind, .commit(repo: "mona/app", message: "Commit 11"))
        XCTAssertEqual(lines[18].kind, .commit(repo: "mona/app", message: "Commit 29"))
        XCTAssertEqual(lines.last?.kind, .more(repo: "mona/app", commits: 11))
    }

    func testManyCommitsGroupByRepoBiggestFirst() {
        let commits = (0..<18).map { commit($0, repo: "mona/app") }
            + (18..<26).map { commit($0, repo: "mona/dotfiles") }
            + (26..<30).map { commit($0, repo: "Mona/Site") }
        let lines = RecapContent.lines(for: commits)
        // Each repo shows its latest 5 (20 / 3 repos, less one for "more").
        XCTAssertEqual(lines.count, 5 + 1 + 5 + 1 + 4)
        XCTAssertEqual(lines[5].kind, .more(repo: "mona/app", commits: 13))
        XCTAssertEqual(lines[11].kind, .more(repo: "mona/dotfiles", commits: 3))
        XCTAssertEqual(lines.last?.kind, .commit(repo: "Mona/Site", message: "Fix it"))
    }

    func testReposPastTheEighthShareOneLine() {
        let commits = (0..<30).map { commit($0, repo: "mona/repo\($0 / 3)") }
        let lines = RecapContent.lines(for: commits)
        XCTAssertLessThanOrEqual(lines.count, RecapContent.maximumLines)
        XCTAssertEqual(lines.last?.kind, .otherRepos(repos: 2, commits: 6))
        XCTAssertEqual(lines.filter { if case .more = $0.kind { true } else { false } }.count, 8)
    }

    func testOnlyCommitsThatCountAreShown() throws {
        var snapshot = Fixture.goalMet.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        let today = snapshot.days.count - 1
        let landed = try XCTUnwrap(snapshot.days[today].commits.first?.landedAt)
        snapshot.days[today].commits.append(CommitRecord(
            id: try XCTUnwrap(CommitID(rawValue: "ffffffffffff")), repo: "mona/private", branch: "main",
            defaultBranch: "main", accounts: [1001], receivedAt: landed, landedAt: landed,
            messageLine: "Left out"
        ))
        snapshot.settings.repoSwitches["mona/private"] = Stamped(false, changedAt: landed)
        let recap = RecapContent.make(today: snapshot.days[today], days: snapshot.days, settings: snapshot.settings,
                                      counted: nil, appsOpenUntil: nil, timeZone: zone, firstWeekday: .monday)
        XCTAssertEqual(recap.total, 5)
        XCTAssertEqual(recap.lines.count, 5)
        XCTAssertFalse(recap.lines.contains { $0.kind == .commit(repo: "mona/private", message: "Left out") })
        // A count passed in wins.
        let counted = RecapContent.make(today: snapshot.days[today], days: snapshot.days,
                                        settings: snapshot.settings, counted: 4, appsOpenUntil: nil, timeZone: zone, firstWeekday: .monday)
        XCTAssertEqual(counted.total, 4)
    }

    // MARK: Pages

    func testANewUserGetsTheShortSequence() throws {
        let recap = try content(.goalMetFirstDay)
        XCTAssertEqual(recap.lines.count, 3)
        XCTAssertEqual(recap.total, 3)
        XCTAssertTrue(recap.pages.isEmpty)
    }

    func testAUsualDayHasTheStreakTheWeekAndTheNextStopInOrder() throws {
        let recap = try content(.goalMet)
        // Met at 1:40 PM against a usual 11:40 AM: slower, so no finish page.
        guard recap.pages.count == 3,
              case .streak(let streak) = recap.pages[0],
              case .week(let week) = recap.pages[1],
              case .milestone(let milestone) = recap.pages[2] else {
            return XCTFail("\(recap.pages)")
        }
        // Met every weekday since the miss on December 3, and today.
        XCTAssertEqual(streak.length, 10)
        XCTAssertEqual(streak.week.map(\.state), [.met, .met, .met, .met, .upcoming, .upcoming, .upcoming])
        XCTAssertEqual(week.total, 5 + 7 + 6 + 5)
        XCTAssertEqual(week.days.map(\.commits), [5, 7, 6, 5, nil, nil, nil])
        XCTAssertEqual(week.best, .none)
        XCTAssertEqual(milestone.milestone, 30)
        XCTAssertEqual(milestone.daysToGo, 20)
    }

    func testTheWeekStartsOnTheLocalesFirstWeekday() throws {
        let recap = try content(.goalMet, firstWeekday: .sunday)
        guard case .streak(let streak) = recap.pages.first,
              let week = recap.pages.lazy.compactMap({ if case .week(let week) = $0 { week } else { nil } }).first else {
            return XCTFail("\(recap.pages)")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // Sunday, December 13, to Saturday, December 19.
        XCTAssertEqual(week.days.map { calendar.component(.weekday, from: $0.date) }, [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(week.days.dropFirst().map(\.commits), [5, 7, 6, 5, nil, nil])
        XCTAssertEqual(streak.week.map { calendar.component(.weekday, from: $0.date) }, [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(streak.week[4].state, .met)
    }

    // Today is Thursday, December 17, and weeks start on Sunday the 13th.

    func testDaysBeforeAMidweekSetUpAreNotMissed() throws {
        let snapshot = Fixture.goalMet.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        let states = try streakWeek(days: Array(snapshot.days.suffix(2)), settings: snapshot.settings)
        XCTAssertEqual(states, [.beforeFirst, .beforeFirst, .beforeFirst, .met, .met, .upcoming, .upcoming])
    }

    func testDaysBeforeStartingFreshMidweekAreNeitherMetNorMissed() throws {
        // Monday was met and Tuesday missed, both before the fresh start.
        var snapshot = Fixture.goalMet.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        let tuesday = snapshot.days.count - 3
        snapshot.days[tuesday].close?.counted = 2
        let kept = try streakWeek(days: snapshot.days, settings: snapshot.settings)
        XCTAssertEqual(kept, [.dayOff, .met, .missed, .met, .met, .upcoming, .upcoming])

        let wednesday = snapshot.days[tuesday + 1].day
        snapshot.syncedMarkers.startFresh = StartFresh.marker(from: wednesday, at: start)
        let shown = StartFresh.visible(snapshot.days, markers: snapshot.syncedMarkers)
        let fresh = try streakWeek(days: shown, settings: snapshot.settings)
        XCTAssertEqual(fresh, [.beforeFirst, .beforeFirst, .beforeFirst, .met, .met, .upcoming, .upcoming])
    }

    func testADayWithNoRecordAfterTheFirstIsStillMissed() throws {
        // Set up on Monday; Tuesday has no record.
        let snapshot = Fixture.goalMet.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        var days = Array(snapshot.days.suffix(4))
        days.remove(at: 1)
        let states = try streakWeek(days: days, settings: snapshot.settings)
        XCTAssertEqual(states, [.beforeFirst, .met, .missed, .met, .met, .upcoming, .upcoming])
    }

    /// The streak page's days, from Sunday, with `days` the ones the app shows.
    private func streakWeek(days: [DayRecord], settings: UserSettings) throws -> [StreakPage.DayState] {
        let recap = try content(days: days, settings: settings, firstWeekday: .sunday)
        guard case .streak(let streak) = recap.pages.first else {
            XCTFail("\(recap.pages)")
            return []
        }
        return streak.week.map(\.state)
    }

    func testAnEarlyFinishGetsItsPageSecond() throws {
        let recap = try content(.goalMetThirty)
        XCTAssertEqual(recap.total, 30)
        XCTAssertLessThanOrEqual(recap.lines.count, RecapContent.maximumLines)
        guard recap.pages.count == 4, case .finish(let finish) = recap.pages[1] else {
            return XCTFail("\(recap.pages)")
        }
        // 9:32 AM against a usual 11:40 AM on Thursdays: 128 minutes, to the hour.
        XCTAssertEqual(finish.earlierBy, .seconds(2 * 60 * 60))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let usual = calendar.dateComponents([.day, .hour, .minute], from: finish.usual)
        XCTAssertEqual([usual.day, usual.hour, usual.minute], [17, 11, 40])
        XCTAssertLessThan(finish.todayShare, finish.usualShare)
    }

    func testTheMilestonePageFollowsTheStreak() throws {
        for fixture in Fixture.allCases {
            let snapshot = fixture.snapshot(now: Fixture.now(in: zone), timeZone: zone)
            guard let today = snapshot.days.last else { continue }
            let pages = RecapContent.make(today: today, days: snapshot.days, settings: snapshot.settings,
                                          counted: nil, appsOpenUntil: nil, timeZone: zone, firstWeekday: .monday).pages
            let hasStreak = pages.contains { if case .streak = $0 { true } else { false } }
            let hasMilestone = pages.contains { if case .milestone = $0 { true } else { false } }
            XCTAssertEqual(hasStreak, hasMilestone, "\(fixture)")
        }
    }
}
