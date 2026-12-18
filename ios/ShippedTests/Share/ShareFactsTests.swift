// ShareFactsTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What the share art says, worked out from the fixtures' day records.
final class ShareFactsTests: XCTestCase {
    private let timeZone = TimeZone(identifier: "America/Chicago") ?? .gmt
    private var days: FixtureCalendar { FixtureCalendar(timeZone: timeZone) }
    private var today: DayKey { days.day(daysBeforeToday: 0) }
    /// Today's cell in the year grid when weeks start on Monday: the
    /// fixtures' today is a Thursday.
    private let thursday = (ShareFacts.gridWeeks - 1) * 7 + 3

    private func records(_ fixture: Fixture) -> [DayRecord] {
        fixture.snapshot(now: Fixture.now(in: timeZone), timeZone: timeZone).days
    }

    private func facts(_ fixture: Fixture, subject: ShareSubject = .streak, counted: Int,
                       todayKind: DayKind = .counting, streak: Int = 10, firstWeekday: Weekday = .monday,
                       adjust: (inout AppSnapshot) -> Void = { _ in }) -> ShareFacts {
        ShareFacts.fixture(fixture, subject: subject, counted: counted, todayKind: todayKind, streak: streak,
                           firstWeekday: firstWeekday, timeZone: timeZone, adjust: adjust)
    }

    func testAMetDayHasAllThreeCards() throws {
        let facts = facts(.goalMet, counted: 5)
        XCTAssertEqual(facts.cards, [.streak, .day, .year])
        XCTAssertEqual(facts.streak, 10)
        XCTAssertEqual(facts.day, ShareFacts.Day(day: today, isToday: true, commits: 5, repos: 1))

        let year = try XCTUnwrap(facts.year)
        XCTAssertEqual(year.year, 2026)
        let total = Stats.yearSoFar(days: records(.goalMet), today: Stats.Today(day: today, counted: 5, goal: 5)).total
        XCTAssertEqual(year.commits, total)
        XCTAssertEqual(year.cells.count, ShareFacts.gridWeeks * 7)
    }

    func testTheYearGridEndsWithThisWeek() throws {
        // The fixtures' today is a Thursday; yesterday shipped 6 of 5.
        let fromMonday = try XCTUnwrap(facts(.goalMet, counted: 5, firstWeekday: .monday).year).cells
        XCTAssertEqual(fromMonday[thursday], ShareFacts.Year.Cell(level: .met, isGoalMet: true, kind: .counting))
        XCTAssertEqual(fromMonday[thursday - 1], ShareFacts.Year.Cell(level: .met, isGoalMet: true, kind: .counting))
        XCTAssertEqual(Array(fromMonday[(thursday + 1)...]), Array(repeating: .empty, count: 3))

        let fromSunday = try XCTUnwrap(facts(.goalMet, counted: 5, firstWeekday: .sunday).year).cells
        XCTAssertEqual(fromSunday[thursday + 1].level, HistoryLevel(commits: 5, goal: 5))
        XCTAssertEqual(Array(fromSunday[(thursday + 2)...]), Array(repeating: .empty, count: 2))
    }

    func testTodayShortOfTheGoalHasNoGoalMark() throws {
        let cells = try XCTUnwrap(facts(.goalMet, counted: 3).year).cells
        XCTAssertEqual(cells[thursday], ShareFacts.Year.Cell(level: .partial, isGoalMet: false, kind: .counting))
    }

    func testADayOffOrLapsedTodayGetsItsMarkAndNeverMeetsTheGoal() throws {
        // Today has the goal's worth of commits, but isn't held to it.
        for kind in [DayKind.dayOff, .lapsed] {
            let cells = try XCTUnwrap(facts(.goalMet, counted: 5, todayKind: kind).year).cells
            XCTAssertEqual(cells[thursday], ShareFacts.Year.Cell(level: .met, isGoalMet: false, kind: kind), "\(kind)")
        }
    }

    func testADayOffOrLapsedDayKeepsItsShadeButNeverMeetsTheGoal() throws {
        // Yesterday ends with 9 commits against a goal of 5: the fullest
        // shade, but a day that wasn't held to the goal.
        let yesterday = days.day(daysBeforeToday: 1)
        for kind in [DayKind.dayOff, .lapsed] {
            let year = try XCTUnwrap(facts(.goalMet, counted: 5) { snapshot in
                guard let index = snapshot.days.firstIndex(where: { $0.day == yesterday }) else {
                    return XCTFail("No record yesterday")
                }
                snapshot.days[index].close?.counted = 9
                snapshot.days[index].close?.kind = kind
            }.year)
            let cell = year.cells[thursday - 1]
            XCTAssertEqual(cell, ShareFacts.Year.Cell(level: .high, isGoalMet: false, kind: kind), "\(kind)")
        }
    }

    func testTheDayCountsEachRepoOnce() throws {
        XCTAssertEqual(facts(.twoAccounts, counted: 4).day?.repos, 2)
    }

    func testAFilteredRepoIsNotCounted() throws {
        let repoOff = facts(.twoAccounts, counted: 2) { snapshot in
            snapshot.settings.repoSwitches["acme/web"] = Stamped<Bool?>(false, changedAt: .distantPast)
        }
        XCTAssertEqual(repoOff.day?.repos, 1)

        let ownerOff = facts(.twoAccounts, counted: 2) { snapshot in
            snapshot.settings.ownerSwitches["acme"] = Stamped(false, changedAt: .distantPast)
        }
        XCTAssertEqual(ownerOff.day?.repos, 1)
    }

    func testABranchCommitCountsByItsRepoRule() throws {
        // A push to a feature branch today that hasn't landed: it counts
        // only where the repo's rule is "Any branch".
        let id = try XCTUnwrap(CommitID(rawValue: "feedfacecafe"))
        func withBranchPush(_ snapshot: inout AppSnapshot) {
            let today = snapshot.days.count - 1
            guard var commit = snapshot.days[today].commits.first else { return XCTFail("No commit today") }
            commit.id = id
            commit.repo = "mona/side-project"
            commit.branch = "feature"
            commit.landedAt = nil
            snapshot.days[today].commits.append(commit)
        }
        XCTAssertEqual(facts(.goalMet, counted: 5, adjust: withBranchPush).day?.repos, 1)

        let anyBranch = facts(.goalMet, counted: 6) { snapshot in
            withBranchPush(&snapshot)
            snapshot.settings.repoBranchRules["mona/side-project"] =
                Stamped<BranchRule?>(.anyBranch, changedAt: .distantPast)
        }
        XCTAssertEqual(anyBranch.day?.repos, 2)
    }

    func testAPastDaysReposStayWithinItsClose() throws {
        // Yesterday ended with 6 commits in one repo. Settings changed since
        // can't make it none, or more repos than commits.
        let yesterday = days.day(daysBeforeToday: 1)
        let allOff = facts(.goalMet, subject: .day(yesterday), counted: 5) { snapshot in
            snapshot.settings.ownerSwitches["mona"] = Stamped(false, changedAt: .distantPast)
        }
        XCTAssertEqual(allOff.day, ShareFacts.Day(day: yesterday, isToday: false, commits: 6, repos: 1))

        let ids = try ["0000000000a0", "0000000000a1"].map { try XCTUnwrap(CommitID(rawValue: $0)) }
        let moreRepos = facts(.goalMet, subject: .day(yesterday), counted: 5) { snapshot in
            guard let index = snapshot.days.firstIndex(where: { $0.day == yesterday }),
                  let first = snapshot.days[index].commits.first else { return XCTFail("No commit yesterday") }
            snapshot.days[index].close?.counted = 2
            for (id, repo) in zip(ids, ["mona/one", "mona/two"]) {
                var commit = first
                commit.id = id
                commit.repo = repo
                snapshot.days[index].commits.append(commit)
            }
        }
        XCTAssertEqual(moreRepos.day?.commits, 2)
        XCTAssertEqual(moreRepos.day?.repos, 2)
    }

    func testAPastDayUsesItsClose() throws {
        let yesterday = days.day(daysBeforeToday: 1)
        let facts = facts(.goalMet, subject: .day(yesterday), counted: 5)
        XCTAssertEqual(facts.day, ShareFacts.Day(day: yesterday, isToday: false, commits: 6, repos: 1))
        XCTAssertEqual(facts.card(preferring: ShareSubject.day(yesterday).card), .day)

        let tomorrow = try XCTUnwrap(today.adding(days: 1))
        XCTAssertNil(self.facts(.goalMet, subject: .day(tomorrow), counted: 5).day)
    }

    func testAStreakOfOneIsShared() {
        let facts = facts(.firstDay, counted: 3, streak: 1)
        XCTAssertEqual(facts.streak, 1)
        XCTAssertEqual(facts.cards, [.streak, .day, .year])
        XCTAssertEqual(self.facts(.firstDay, counted: 3, streak: -1).streak, 0)
    }

    func testNothingShippedHasNoCards() {
        let facts = facts(.firstDay, counted: 0, streak: 0)
        XCTAssertEqual(facts, ShareFacts.none)
        XCTAssertTrue(facts.cards.isEmpty)
        XCTAssertNil(facts.card(preferring: .streak))
    }

    func testTheFirstCardFollowsWhereShareWasOpened() {
        let facts = facts(.goalMet, counted: 5)
        XCTAssertEqual(ShareSubject.streak.card, .streak)
        XCTAssertEqual(ShareSubject.day(today).card, .day)
        XCTAssertEqual(ShareSubject.year(2026).card, .year)
        for card in ShareCard.allCases {
            XCTAssertEqual(facts.card(preferring: card), card)
        }

        let noStreak = self.facts(.goalMet, counted: 5, streak: 0)
        XCTAssertEqual(noStreak.card(preferring: .streak), .day)
    }

    func testTheArtHoldsNoNamesOrMessages() {
        let described = String(describing: facts(.twoAccounts, counted: 4))
        for word in ["mona", "acme", "hello-world", "README", "Fix", "main"] {
            XCTAssertFalse(described.contains(word), word)
        }
    }
}

extension ShareFacts {
    /// The facts for a fixture on its Thursday, with today's count, kind and
    /// the streak given, against a goal of 5. `adjust` changes the fixture's
    /// records or settings first.
    static func fixture(_ fixture: Fixture, subject: ShareSubject = .streak, counted: Int,
                        todayKind: DayKind = .counting, streak: Int = 10, firstWeekday: Weekday = .monday,
                        timeZone: TimeZone,
                        adjust: (inout AppSnapshot) -> Void = { _ in }) -> ShareFacts {
        let calendar = FixtureCalendar(timeZone: timeZone)
        var snapshot = fixture.snapshot(now: Fixture.now(in: timeZone), timeZone: timeZone)
        adjust(&snapshot)
        return make(
            subject: subject,
            days: snapshot.days,
            today: Stats.Today(day: calendar.day(daysBeforeToday: 0), counted: counted, goal: 5),
            todayKind: todayKind,
            streak: streak,
            firstWeekday: firstWeekday,
            settings: snapshot.settings,
            timeZone: timeZone
        )
    }
}
