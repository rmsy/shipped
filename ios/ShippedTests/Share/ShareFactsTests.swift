// ShareFactsTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What the share art says, worked out from the fixtures' day records.
final class ShareFactsTests: XCTestCase {
    private let timeZone = TimeZone(identifier: "America/Chicago") ?? .gmt
    private var days: FixtureCalendar { FixtureCalendar(timeZone: timeZone) }
    private var today: DayKey { days.day(daysBeforeToday: 0) }

    private func records(_ fixture: Fixture) -> [DayRecord] {
        fixture.snapshot(now: Fixture.now(in: timeZone), timeZone: timeZone).days
    }

    private func facts(_ fixture: Fixture, subject: ShareSubject = .streak, counted: Int, streak: Int = 10,
                       firstWeekday: Weekday = .monday,
                       counts: (CommitRecord) -> Bool = { _ in true }) -> ShareFacts {
        ShareFacts.fixture(fixture, subject: subject, counted: counted, streak: streak, firstWeekday: firstWeekday,
                           timeZone: timeZone, counts: counts)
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
        let thursday = (ShareFacts.gridWeeks - 1) * 7 + 3
        XCTAssertEqual(fromMonday[thursday], HistoryLevel(commits: 5, goal: 5))
        XCTAssertEqual(fromMonday[thursday - 1], HistoryLevel(commits: 6, goal: 5))
        XCTAssertEqual(Array(fromMonday[(thursday + 1)...]), Array(repeating: .empty, count: 3))

        let fromSunday = try XCTUnwrap(facts(.goalMet, counted: 5, firstWeekday: .sunday).year).cells
        XCTAssertEqual(fromSunday[thursday + 1], HistoryLevel(commits: 5, goal: 5))
        XCTAssertEqual(Array(fromSunday[(thursday + 2)...]), Array(repeating: .empty, count: 2))
    }

    func testTheDayCountsEachRepoOnce() throws {
        XCTAssertEqual(facts(.twoAccounts, counted: 4).day?.repos, 2)
        let one = facts(.twoAccounts, counted: 2, counts: { $0.repo != "acme/web" })
        XCTAssertEqual(one.day?.repos, 1)
    }

    func testAPastDayUsesItsClose() throws {
        let yesterday = days.day(daysBeforeToday: 1)
        let facts = facts(.goalMet, subject: .day(yesterday), counted: 5)
        XCTAssertEqual(facts.day, ShareFacts.Day(day: yesterday, isToday: false, commits: 6, repos: 1))
        XCTAssertEqual(facts.card(preferring: ShareSubject.day(yesterday).card), .day)

        let tomorrow = try XCTUnwrap(ShareDayMath.adding(1, to: today))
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

    func testDayMath() throws {
        XCTAssertEqual(ShareDayMath.weekday(calendarWeekday: 1), .sunday)
        XCTAssertEqual(ShareDayMath.weekday(calendarWeekday: 2), .monday)
        XCTAssertNil(ShareDayMath.weekday(calendarWeekday: 8))
        XCTAssertEqual(ShareDayMath.weekday(today), .thursday)
        XCTAssertEqual(ShareDayMath.daysSinceWeekStart(today, firstWeekday: .monday), 3)
        XCTAssertEqual(ShareDayMath.daysSinceWeekStart(today, firstWeekday: .sunday), 4)
        XCTAssertEqual(ShareDayMath.daysSinceWeekStart(today, firstWeekday: .thursday), 0)
        let newYear = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 31))
        XCTAssertEqual(ShareDayMath.adding(1, to: newYear), DayKey(year: 2027, month: 1, day: 1))
    }
}

extension ShareFacts {
    /// The facts for a fixture on its Thursday, with today's count and the
    /// streak given, against a goal of 5.
    static func fixture(_ fixture: Fixture, subject: ShareSubject = .streak, counted: Int, streak: Int = 10,
                        firstWeekday: Weekday = .monday, timeZone: TimeZone,
                        counts: (CommitRecord) -> Bool = { _ in true }) -> ShareFacts {
        let calendar = FixtureCalendar(timeZone: timeZone)
        return make(
            subject: subject,
            days: fixture.snapshot(now: Fixture.now(in: timeZone), timeZone: timeZone).days,
            today: Stats.Today(day: calendar.day(daysBeforeToday: 0), counted: counted, goal: 5),
            streak: streak,
            firstWeekday: firstWeekday,
            counts: counts
        )
    }
}
