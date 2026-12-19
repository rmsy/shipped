// MotivationTests.swift
import Foundation
import XCTest
import SharedKit
@testable import Shipped

/// The picker for each kind of moment, taking turns without repeats, the
/// same lines for the same day, and only approved lines ever shown.
final class MotivationPickerTests: XCTestCase {
    // MARK: - The first line

    func testBeforeTheGoalTheFirstLineFitsTheMoment() throws {
        let cases: [(String, (inout MotivationMoment) -> Void, MotivationKind)] = [
            ("first day", { $0.isFirstDay = true }, .firstDay),
            ("one to go", { $0.count = 4 }, .oneToGo),
            ("last hours", { $0.isLastHours = true }, .lastHours),
            ("back from a day off", { $0.isBackFromDayOff = true }, .backFromDayOff),
            ("underway", { $0.count = 2 }, .underway),
            ("morning", { $0.timeOfDay = .morning }, .morning),
            ("afternoon", { $0.timeOfDay = .afternoon }, .ready),
            ("evening", { $0.timeOfDay = .evening }, .ready),
        ]
        for (name, change, kind) in cases {
            var moment = try Self.moment()
            change(&moment)
            XCTAssertEqual(MotivationPicker.lines(for: moment, approved: .everything).headline.kind, kind, name)
        }
    }

    func testOnceTheGoalIsMetTheFirstLineFitsTheMoment() throws {
        let cases: [(String, (inout MotivationMoment) -> Void, MotivationKind)] = [
            ("first day", { $0.isFirstDay = true }, .firstDayMet),
            ("a milestone", { $0.streak = 30 }, .milestone),
            ("past the goal", { $0.count = 7 }, .aboveGoal),
            ("any other day", { _ in }, .met),
        ]
        for (name, change, kind) in cases {
            var moment = try Self.moment(count: 5, isGoalMet: true)
            change(&moment)
            XCTAssertEqual(MotivationPicker.lines(for: moment, approved: .everything).headline.kind, kind, name)
        }
    }

    func testACountAtTheGoalBeforeItIsMetSaysNothingIsLeft() throws {
        let lines = MotivationPicker.lines(for: try Self.moment(count: 5), approved: .everything)
        XCTAssertEqual(lines.headline.kind, .ready)
        XCTAssertNil(lines.detail)
    }

    func testTheMostParticularMomentWins() throws {
        var moment = try Self.moment(count: 4)
        moment.isLastHours = true
        moment.timeOfDay = .evening
        XCTAssertEqual(MotivationPicker.headlineKinds(moment), [.oneToGo, .lastHours, .underway, .ready])

        var first = try Self.moment()
        first.isFirstDay = true
        first.timeOfDay = .morning
        XCTAssertEqual(MotivationPicker.headlineKinds(first), [.firstDay, .morning, .ready])
    }

    func testAKindWithNoApprovedLineGivesWayToTheNext() throws {
        var moment = try Self.moment(count: 4)
        moment.isLastHours = true
        let approved = MotivationApproval(lines: [.stillTime, .goShip, .remaining], quotes: [])
        XCTAssertEqual(MotivationPicker.lines(for: moment, approved: approved).headline, .stillTime)
    }

    // MARK: - The second line

    func testBeforeTheGoalTheSecondLineSaysWhatIsLeft() throws {
        XCTAssertEqual(MotivationPicker.lines(for: try Self.moment(count: 3)).detail, .line(.remaining))
        XCTAssertEqual(MotivationPicker.lines(for: try Self.moment(count: 3), approved: .everything).detail,
                       .line(.remaining))
        // The count reached the goal, but the goal isn't met yet.
        XCTAssertNil(MotivationPicker.lines(for: try Self.moment(count: 5)).detail)
    }

    /// With the apps already open for another reason, the line says what's
    /// left without promising them (#410); the first line doesn't change.
    func testWithTheAppsAlreadyOpenTheSecondLinePromisesNothing() throws {
        var moment = try Self.moment(count: 3)
        let locked = MotivationPicker.lines(for: moment)
        moment.appsAlreadyOpen = true
        let open = MotivationPicker.lines(for: moment)
        XCTAssertEqual(open.detail, .line(.remainingToGoal))
        XCTAssertEqual(open.headline, locked.headline)
        XCTAssertEqual(MotivationPicker.lines(for: moment, approved: .everything).detail, .line(.remainingToGoal))
        XCTAssertEqual(MotivationPicker.board(count: 3, goal: 5, isGoalMet: false, appsAlreadyOpen: true),
                       MotivationLines(headline: .goShip, detail: .line(.remainingToGoal)))

        moment.count = 5
        XCTAssertNil(MotivationPicker.lines(for: moment).detail, "nothing left to say")
        moment.isGoalMet = true
        XCTAssertNotEqual(MotivationPicker.lines(for: moment).detail, .line(.remainingToGoal))
    }

    func testOnceTheGoalIsMetTheSecondLineTakesTurnsAmongWhatIsTrue() throws {
        var moment = try Self.moment(count: 5, isGoalMet: true)
        XCTAssertEqual(MotivationPicker.detailKinds(moment), [.quote, .line(.afterGoal)])

        moment.trend = .rising
        moment.isLongestStreak = true
        moment.topRepo = "mona/hello-world"
        XCTAssertEqual(MotivationPicker.detailKinds(moment), [
            .line(.rising), .line(.longestStreak), .line(.repo), .quote, .line(.afterGoal),
        ])
        let shown = Set(try Self.days(60).map { day in
            moment.day = day
            return try XCTUnwrap(Self.detailKind(MotivationPicker.lines(for: moment, approved: .everything).detail))
        })
        XCTAssertEqual(shown, Set(MotivationPicker.detailKinds(moment)))
    }

    func testASustainedRunGetsTheRechargeNote() throws {
        var moment = try Self.moment(count: 5, isGoalMet: true)
        moment.trend = .rising
        moment.isSustainedRun = true
        XCTAssertEqual(MotivationPicker.detailKinds(moment).first, .line(.recharge))
        XCTAssertFalse(MotivationPicker.detailKinds(moment).contains(.line(.rising)))
    }

    func testASlowingWeekNeverGetsALineAboutIt() throws {
        let neutral: Set<MotivationPicker.DetailKind> = [.quote, .line(.afterGoal)]
        for trend in [Stats.Direction.slowing, nil] {
            var moment = try Self.moment(count: 5, isGoalMet: true)
            moment.trend = trend
            for day in try Self.days(60) {
                moment.day = day
                let lines = MotivationPicker.lines(for: moment, approved: .everything)
                let kind = try XCTUnwrap(Self.detailKind(lines.detail))
                XCTAssertTrue(neutral.contains(kind), "\(String(describing: trend)) \(day)")
                XCTAssertEqual(lines.headline.kind, .met)
            }
        }
    }

    // MARK: - Taking turns

    func testALineComesBackOnlyAfterEveryOtherLineOfItsKind() throws {
        let days = try Self.days(90)
        for moment in try Self.everyMoment() {
            var last: [String: Int] = [:]
            var shown = moment
            for (offset, day) in days.enumerated() {
                shown.day = day
                let lines = MotivationPicker.lines(for: shown, approved: .everything)
                for (id, poolSize) in Self.shownIDs(lines) {
                    if let previous = last[id] {
                        XCTAssertGreaterThanOrEqual(offset - previous, min(14, poolSize), "\(id) in \(moment)")
                    }
                    last[id] = offset
                }
            }
        }
    }

    func testALineComesBackNoSoonerWhenWhatIsTrueChangesDayToDay() throws {
        var moment = try Self.moment(count: 5, isGoalMet: true)
        var last: [String: Int] = [:]
        for (offset, day) in try Self.days(120).enumerated() {
            moment.day = day
            moment.trend = offset % 3 == 0 ? .rising : nil
            moment.topRepo = offset % 2 == 0 ? "mona/hello-world" : nil
            moment.isLongestStreak = offset % 5 < 2
            let lines = MotivationPicker.lines(for: moment, approved: .everything)
            for (id, poolSize) in Self.shownIDs(lines) {
                if let previous = last[id] {
                    XCTAssertGreaterThanOrEqual(offset - previous, min(14, poolSize), "\(id) on \(day)")
                }
                last[id] = offset
            }
        }
    }

    func testEveryQuoteGetsADay() throws {
        var moment = try Self.moment(count: 5, isGoalMet: true)
        moment.trend = .steady
        var shown: Set<Quote.ID> = []
        for day in try Self.days(365) {
            moment.day = day
            if case .quote(let id) = MotivationPicker.lines(for: moment, approved: .everything).detail {
                shown.insert(id)
            }
        }
        XCTAssertEqual(shown, Set(Quotes.all.map(\.id)))
    }

    func testAPoolOf14OrMoreNeverRepeatsWithin14Days() {
        let pool = Array(0..<20)
        for start in -40...40 {
            let window = (start..<start + 14).compactMap { MotivationPicker.turn(of: pool, day: $0) }
            XCTAssertEqual(Set(window).count, 14, "from day \(start)")
        }
    }

    func testTheSameDayGivesTheSameLines() throws {
        for moment in try Self.everyMoment() {
            XCTAssertEqual(MotivationPicker.lines(for: moment, approved: .everything),
                           MotivationPicker.lines(for: moment, approved: .everything))
        }
        // Another day, other lines.
        let moment = try Self.moment(count: 5, isGoalMet: true)
        var next = moment
        next.day = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 18))
        XCTAssertNotEqual(MotivationPicker.lines(for: moment, approved: .everything),
                          MotivationPicker.lines(for: next, approved: .everything))
    }

    // MARK: - Approval

    func testOnlyApprovedLinesAreEverShown() throws {
        let partial = MotivationApproval(lines: [.keepGoing, .longestYet],
                                         quotes: ["torvalds.showMeTheCode"])
        let moments = try Self.everyMoment()
        let days = try Self.days(30)
        for approved in [MotivationApproval.shipping, partial] {
            for moment in moments {
                var shown = moment
                for day in days {
                    shown.day = day
                    let lines = MotivationPicker.lines(for: shown, approved: approved)
                    XCTAssertTrue(approved.lines.contains(lines.headline), "\(lines.headline)")
                    switch lines.detail {
                    case .line(let line): XCTAssertTrue(approved.lines.contains(line), "\(line)")
                    case .quote(let quote): XCTAssertTrue(approved.quotes.contains(quote), quote)
                    case nil: break
                    }
                }
            }
        }
    }

    func testOnlyWhatIsaacApprovedShips() {
        XCTAssertEqual(MotivationApproval.shipping.lines,
                       [.goShip, .remaining, .remainingToGoal, .wellDone, .appsOpen])
        XCTAssertEqual(MotivationApproval.shipping.quotes, ["agile.workingSoftware"])
        XCTAssertEqual(MotivationPicker.board(count: 3, goal: 5, isGoalMet: false),
                       MotivationLines(headline: .goShip, detail: .line(.remaining)))
        XCTAssertEqual(MotivationPicker.board(count: 5, goal: 5, isGoalMet: true),
                       MotivationLines(headline: .wellDone, detail: .line(.appsOpen)))
    }

    func testTheBoardsLinesAreAlwaysApproved() {
        XCTAssertTrue(MotivationApproval(lines: [], quotes: []).lines.isSuperset(of: MotivationLineID.board))
        XCTAssertTrue(MotivationApproval(lines: [], quotes: []).lines.contains(.remainingToGoal))
    }

    func testEveryKindHasALine() {
        for kind in MotivationKind.allCases {
            XCTAssertFalse(MotivationLineID.pool(kind).isEmpty, "\(kind)")
        }
    }

    // MARK: - Helpers

    /// Thursday, December 17, 2026, 2 PM: nothing shipped of 5, a 12-day
    /// streak, no trend yet.
    static func moment(count: Int = 0, isGoalMet: Bool = false) throws -> MotivationMoment {
        MotivationMoment(
            day: try XCTUnwrap(DayKey(year: 2026, month: 12, day: 17)),
            timeOfDay: .afternoon,
            isLastHours: false,
            count: count,
            goal: 5,
            isGoalMet: isGoalMet,
            streak: 12,
            isTodayInStreak: isGoalMet,
            isLongestStreak: false,
            trend: nil,
            isSustainedRun: false,
            isFirstDay: false,
            isBackFromDayOff: false,
            topRepo: nil
        )
    }

    /// A moment for every combination of what the picker reads.
    static func everyMoment() throws -> [MotivationMoment] {
        var moments: [MotivationMoment] = []
        for (count, met) in [(0, false), (2, false), (4, false), (5, false), (5, true), (8, true)] {
            for flags in 0..<64 {
                var moment = try Self.moment(count: count, isGoalMet: met)
                moment.isFirstDay = flags & 1 != 0
                moment.isLastHours = flags & 2 != 0
                moment.isBackFromDayOff = flags & 4 != 0
                moment.isLongestStreak = flags & 8 != 0
                moment.topRepo = flags & 16 != 0 ? "mona/hello-world" : nil
                moment.timeOfDay = flags & 32 != 0 ? .morning : .evening
                for trend in [Stats.Direction.rising, .steady, .slowing, nil] {
                    moment.trend = trend
                    moment.isSustainedRun = trend == .rising && flags & 1 == 0
                    moments.append(moment)
                }
            }
        }
        var milestone = try Self.moment(count: 5, isGoalMet: true)
        milestone.streak = 7
        moments.append(milestone)
        for count in [0, 2, 4, 5] {
            var open = try Self.moment(count: count)
            open.appsAlreadyOpen = true
            moments.append(open)
        }
        return moments
    }

    /// `count` days from December 17, 2026.
    static func days(_ count: Int) throws -> [DayKey] {
        let start = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 17))
        return try (0..<count).map { try XCTUnwrap(start.adding(days: $0)) }
    }

    static func detailKind(_ detail: MotivationLines.Detail?) -> MotivationPicker.DetailKind? {
        switch detail {
        case .line(let line): .line(line.kind)
        case .quote: .quote
        case nil: nil
        }
    }

    /// The IDs on screen, each with the size of the pool it takes turns in.
    static func shownIDs(_ lines: MotivationLines) -> [(String, Int)] {
        var shown = [(lines.headline.rawValue, MotivationLineID.pool(lines.headline.kind).count)]
        switch lines.detail {
        case .line(let line): shown.append((line.rawValue, MotivationLineID.pool(line.kind).count))
        case .quote(let quote): shown.append((quote, Quotes.all.count))
        case nil: break
        }
        return shown
    }
}

/// The moment worked out from the fixtures' day records.
@MainActor
final class MotivationMomentTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .gmt

    func testTheFirstDayIsTheFirstDay() throws {
        let moment = try moment(.firstDay)
        XCTAssertTrue(moment.isFirstDay)
        XCTAssertFalse(moment.isBackFromDayOff)
        XCTAssertEqual(moment.streak, 0)
        XCTAssertNil(moment.trend)
        XCTAssertFalse(moment.isSustainedRun)
    }

    func testAnOrdinaryThursdayAfternoon() throws {
        let moment = try moment(.threeOfFive)
        XCTAssertFalse(moment.isFirstDay)
        XCTAssertFalse(moment.isBackFromDayOff)
        XCTAssertEqual(moment.timeOfDay, .afternoon)
        XCTAssertFalse(moment.isLastHours)
        XCTAssertEqual(moment.count, 3)
        XCTAssertEqual(moment.remaining, 2)
        XCTAssertNil(moment.topRepo, "one repo is no breakdown")
        XCTAssertNotNil(moment.trend)
    }

    func testTheStreakIsTheModels() throws {
        let store = FakeStore(.goalMet, timeZone: zone)
        let model = AppModel(source: store)
        let met = try moment(model)
        XCTAssertEqual(met.streak, model.streak)
        XCTAssertEqual(met.streak, 10)
        XCTAssertTrue(met.isTodayInStreak)
    }

    /// An ended subscription stops today adding to the streak, so the line
    /// says the header's 9, not 10, and today reaches no milestone.
    func testAnEndedSubscriptionKeepsTodayOutOfTheStreak() throws {
        let now = Fixture.now(in: zone)
        var snapshot = Fixture.goalMet.snapshot(now: now, timeZone: zone)
        snapshot.subscription?.status = .expired
        let model = AppModel(source: FakeStore(snapshot, now: now, timeZone: zone))
        XCTAssertEqual(model.subscription?.status, .expired)
        XCTAssertEqual(model.isGoalMet, true)
        let lapsed = try moment(model)
        XCTAssertEqual(lapsed.streak, model.streak)
        XCTAssertEqual(lapsed.streak, 9)
        XCTAssertTrue(lapsed.isGoalMet)
        XCTAssertFalse(lapsed.isTodayInStreak)
        XCTAssertEqual(lapsed.values.streak, 9, "the words say the same")
    }

    func testAMilestoneIsReachedOnlyOnADayInTheStreak() throws {
        var moment = try MotivationPickerTests.moment(count: 5, isGoalMet: true)
        moment.streak = 7
        XCTAssertEqual(moment.milestone, 7)
        moment.isTodayInStreak = false
        XCTAssertNil(moment.milestone, "yesterday's milestone, not today's")
    }

    func testTheTopRepoNeedsTwoReposAndOneAhead() throws {
        XCTAssertEqual(try moment(.twoAccounts).topRepo, "mona/hello-world")
    }

    func testTimesOfDay() throws {
        func time(_ hour: Int) throws -> Date {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            return try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: hour)))
        }
        XCTAssertEqual(MotivationMoment.timeOfDay(try time(3), in: zone), .evening)
        XCTAssertEqual(MotivationMoment.timeOfDay(try time(4), in: zone), .morning)
        XCTAssertEqual(MotivationMoment.timeOfDay(try time(12), in: zone), .afternoon)
        XCTAssertEqual(MotivationMoment.timeOfDay(try time(17), in: zone), .evening)
    }

    private func moment(_ fixture: Fixture) throws -> MotivationMoment {
        try moment(AppModel(source: FakeStore(fixture, timeZone: zone)))
    }

    /// The moment as Today's lines make it from `model`.
    private func moment(_ model: AppModel) throws -> MotivationMoment {
        MotivationMoment.make(
            interval: try XCTUnwrap(model.todayInterval), now: model.now, timeZone: model.timeZone,
            count: try XCTUnwrap(model.todayCount), goal: model.goal, isGoalMet: try XCTUnwrap(model.isGoalMet),
            days: model.days, settings: model.settings, streaks: try XCTUnwrap(model.streaks),
            appsAlreadyOpen: false
        )
    }
}

/// "Your longest streak yet" needs a streak longer than every one before.
final class MotivationStreakTests: XCTestCase {
    func testMatchingTheOldBestIsNotANewBest() throws {
        // An earlier streak of 6, a missed day, then the running streak.
        XCTAssertFalse(try moment(earlier: 6, current: 6).isLongestStreak)
        XCTAssertTrue(try moment(earlier: 6, current: 7).isLongestStreak)
        XCTAssertFalse(try moment(earlier: 0, current: 2).isLongestStreak, "too short to call")
        XCTAssertTrue(try moment(earlier: 0, current: 3).isLongestStreak)
    }

    /// Today met, after `current - 1` met days, a missed day and `earlier`
    /// met days before it. Every day counts.
    private func moment(earlier: Int, current: Int) throws -> MotivationMoment {
        let zone = TimeZone.gmt
        let today = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 17))
        let start = Date(timeIntervalSince1970: 1_797_465_600) // 2026-12-17 00:00 GMT
        var settings = UserSettings.initial
        settings.countingDays = Stamped(try XCTUnwrap(CountingDays(Set(Weekday.allCases))), changedAt: start)
        let goal = settings.goal.value
        let pastMet = Array(repeating: true, count: earlier) + [false] + Array(repeating: true, count: current - 1)
        let days: [DayRecord] = try pastMet.enumerated().map { index, met in
            let day = try XCTUnwrap(today.adding(days: index - pastMet.count))
            return DayRecord(day: day, close: DayClose(goal: goal, counted: met ? goal : 0, kind: .counting,
                                                       closedAt: start))
        }
        let streaks = Streaks.summary(days: days, today: today, todayMet: true,
                                      countingDays: settings.countingDays.value, endedSeen: nil)
        return MotivationMoment.make(
            interval: DayInterval(day: today, start: start, end: start.addingTimeInterval(86_400)),
            now: start.addingTimeInterval(14 * 3600), timeZone: zone, count: goal, goal: goal, isGoalMet: true,
            days: days + [DayRecord(day: today)], settings: settings, streaks: streaks,
            appsAlreadyOpen: false
        )
    }
}

/// The quote file: every quote sourced and linked.
final class QuoteTests: XCTestCase {
    func testEveryQuoteSaysWhoWhereAndLinksToIt() {
        XCTAssertEqual(Set(Quotes.all.map(\.id)).count, Quotes.all.count, "IDs are unique")
        for quote in Quotes.all {
            XCTAssertFalse(quote.text.isEmpty, quote.id)
            XCTAssertFalse(quote.person.isEmpty, quote.id)
            XCTAssertFalse(quote.source.isEmpty, quote.id)
            XCTAssertEqual(URL(string: quote.link)?.scheme, "https", quote.id)
        }
    }

    func testAQuoteShowsAPublishedTranslationOrItsOriginal() {
        var quote = Quote(id: "test", text: "Real artists ship.", language: "en", person: "Steve Jobs",
                          source: "1983", link: "https://example.com")
        XCTAssertEqual(quote.text(for: "de"), "Real artists ship.")
        quote.translations["de"] = Quote.Translation(text: "Echte Künstler liefern.", source: "A book",
                                                     link: "https://example.com/de")
        XCTAssertEqual(quote.text(for: "de"), "Echte Künstler liefern.")
        XCTAssertEqual(quote.text(for: "en"), "Real artists ship.")
        XCTAssertEqual(quote.text(for: nil), "Real artists ship.")
    }
}
