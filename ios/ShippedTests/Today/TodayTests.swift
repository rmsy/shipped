// TodayTests.swift
import SwiftUI
import UIKit
import XCTest
import SharedKit
@testable import Shipped

/// Today's states, worked out from each fixture as the model would give
/// them. The fixtures' Thursday is December 17, 2026; days Monday to Friday
/// counted and met a goal of 5 for the 40 days before it, except the ones
/// each fixture misses.
@MainActor
final class TodayStateTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .gmt

    func testFirstDayHasNoStreakAndNothingCounted() throws {
        let state = TodayState(try input(.firstDay))
        XCTAssertEqual(state.phase, .counting)
        XCTAssertEqual(state.count, 0)
        XCTAssertEqual(state.goal, 3)
        XCTAssertFalse(state.isGoalMet)
        XCTAssertEqual(state.streak, 0)
        XCTAssertNil(state.ended)
    }

    func testThreeOfFiveFillsPartway() throws {
        let state = TodayState(try input(.threeOfFive))
        XCTAssertEqual(state.phase, .counting)
        XCTAssertEqual(state.count, 3)
        XCTAssertEqual(state.goal, 5)
        XCTAssertFalse(state.isGoalMet)
        // Missed December 3; met every counting day since: Dec 4, 7-11, 14-16.
        XCTAssertEqual(state.streak, 9)
        XCTAssertNil(state.ended)
        XCTAssertEqual(state.fillLevel, 3.0 / 5.0 * 0.78, accuracy: 0.0001)
    }

    func testGoalMetAddsTodayToTheStreak() throws {
        let state = TodayState(try input(.goalMet))
        XCTAssertTrue(state.isGoalMet)
        XCTAssertEqual(state.count, 5)
        XCTAssertEqual(state.streak, 10)
        XCTAssertEqual(state.fillLevel, 1)
    }

    func testACountAboveTheGoalKeepsCounting() throws {
        let state = TodayState(try input(.sevenOfFive))
        XCTAssertTrue(state.isGoalMet)
        XCTAssertEqual(state.count, 7)
        XCTAssertEqual(state.goal, 5)
        XCTAssertEqual(state.streak, 10)
        XCTAssertEqual(state.fillLevel, 1)
    }

    func testDayOffSaysWhenLockingStartsAgainAndKeepsTheStreak() throws {
        let state = TodayState(try input(.dayOff))
        XCTAssertEqual(state.phase, .dayOff(back: DayKey(year: 2026, month: 12, day: 18)))
        XCTAssertEqual(state.streak, 9)
        XCTAssertNil(state.ended)
    }

    func testCommitsOnADayOffStillShow() throws {
        var dayOff = try input(.dayOff)
        dayOff.count = 2
        let state = TodayState(dayOff)
        XCTAssertEqual(state.count, 2)
        XCTAssertEqual(state.phase, .dayOff(back: DayKey(year: 2026, month: 12, day: 18)))
    }

    func testStreakEndedShowsTheStreakAndTheBest() throws {
        let state = TodayState(try input(.streakEnded))
        XCTAssertEqual(state.streak, 0)
        let end = try XCTUnwrap(state.ended)
        // November 9 to December 15, counting days only.
        XCTAssertEqual(end.length, 27)
        XCTAssertEqual(end.best, 27)
        XCTAssertTrue(end.wasTheBest)
        XCTAssertEqual(end.lastDay, DayKey(year: 2026, month: 12, day: 15))
        XCTAssertEqual(end.missed, .yesterday)
    }

    func testStreakEndedShowsOnce() throws {
        var seen = try input(.streakEnded)
        seen.endedSeen = DayKey(year: 2026, month: 12, day: 15)
        XCTAssertNil(TodayState(seen).ended)
    }

    func testStreakEndedNamesAMissedDayInTheLastWeek() throws {
        var later = try input(.streakEnded)
        later.day = DayKey(year: 2026, month: 12, day: 18)
        let end = try XCTUnwrap(TodayState(later).ended)
        XCTAssertEqual(end.missed, .on(try XCTUnwrap(DayKey(year: 2026, month: 12, day: 16))))

        later.day = DayKey(year: 2026, month: 12, day: 28)
        XCTAssertEqual(try XCTUnwrap(TodayState(later).ended).missed, .earlier)
    }

    func testAnEndedStreakShorterThanTheBestSaysTheBest() throws {
        // Missed 14 days ago (an 18-day run before it) and again yesterday
        // (a 8-day run): the best is still 18.
        let snapshot = Fixture.threeOfFive.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        var days = snapshot.days
        let yesterday = days.count - 2
        days[yesterday].close = DayClose(goal: 5, counted: 2, kind: .counting,
                                         closedAt: try XCTUnwrap(days[yesterday].close?.closedAt))
        var input = try input(.threeOfFive)
        input.days = days
        let end = try XCTUnwrap(TodayState(input).ended)
        XCTAssertEqual(end.length, 8)
        XCTAssertEqual(end.best, 18)
        XCTAssertFalse(end.wasTheBest)
    }

    func testShippingTodayCanStartAStreakOnlyOnAnUnmetCountingDay() throws {
        XCTAssertTrue(TodayState(try input(.streakEnded)).canStartStreakToday)
        XCTAssertFalse(TodayState(try input(.goalMet)).canStartStreakToday)
        XCTAssertFalse(TodayState(try input(.dayOff)).canStartStreakToday)
    }

    func testACountAtTheGoalBeforeItIsMetStaysBelowTheMetLevel() throws {
        var reached = try input(.goalMet)
        reached.isGoalMet = false
        let state = TodayState(reached)
        XCTAssertEqual(state.fillLevel, TodayState.highestUnmetLevel)
        XCTAssertNil(TodayLines.detail(count: state.count, goal: state.goal, isGoalMet: false))
        XCTAssertNotNil(TodayLines.detail(count: 3, goal: 5, isGoalMet: false))
        XCTAssertNotNil(TodayLines.detail(count: 7, goal: 5, isGoalMet: true))
    }

    func testWithoutTodaysDayItShowsTheCountAsItStands() {
        let state = TodayState(TodayInput(day: nil, count: nil, isGoalMet: nil, goal: 5, days: [],
                                          countingDays: .weekdays, endedSeen: nil))
        XCTAssertEqual(state.phase, .counting)
        XCTAssertEqual(state.count, 0)
        XCTAssertFalse(state.isGoalMet)
        XCTAssertEqual(state.streak, 0)
    }

    func testTheCountChangesWhenTheStoreChanges() throws {
        let store = FakeStore(.threeOfFive, timeZone: zone)
        let model = AppModel(source: store)
        try XCTSkipIf(model.todayCount == nil, "Counting is a stub until #95 lands.")
        XCTAssertEqual(TodayState(TodayInput(model: model)).count, 3)

        var snapshot = store.snapshot
        let today = snapshot.days.count - 1
        var commit = try XCTUnwrap(snapshot.days[today].commits.last)
        commit.id = try XCTUnwrap(CommitID(rawValue: "abcdef012345"))
        snapshot.days[today].commits.append(commit)
        store.replace(snapshot)
        model.reload()
        XCTAssertEqual(TodayState(TodayInput(model: model)).count, 4)
    }

    /// The input the model would give on `fixture`, with today's count as
    /// counting gives it for the fixtures: every commit is on the default
    /// branch and weighs 1.
    private func input(_ fixture: Fixture) throws -> TodayInput {
        let snapshot = fixture.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        let today = try XCTUnwrap(snapshot.days.last)
        let goal = snapshot.settings.goal.value
        let count = today.commits.reduce(0) { $0 + $1.weight }
        return TodayInput(
            day: today.day,
            count: count,
            isGoalMet: count >= goal,
            goal: goal,
            days: snapshot.days,
            countingDays: snapshot.settings.countingDays.value,
            endedSeen: snapshot.syncedMarkers.streakEndedSeen.value
        )
    }
}

final class TodayCalendarTests: XCTestCase {
    func testWeekdays() throws {
        XCTAssertEqual(TodayCalendar.weekday(try key(2026, 12, 17)), .thursday)
        XCTAssertEqual(TodayCalendar.weekday(try key(2026, 12, 20)), .sunday)
        XCTAssertEqual(TodayCalendar.weekday(try key(2027, 1, 1)), .friday)
    }

    func testAddingCrossesMonthsAndYears() throws {
        XCTAssertEqual(TodayCalendar.adding(15, to: try key(2026, 12, 17)), try key(2027, 1, 1))
        XCTAssertEqual(TodayCalendar.adding(-17, to: try key(2026, 12, 17)), try key(2026, 11, 30))
    }

    func testTheNextCountingDaySkipsDaysOff() throws {
        XCTAssertEqual(TodayCalendar.nextCountingDay(after: try key(2026, 12, 18), countingDays: .weekdays),
                       try key(2026, 12, 21))
        let mondays = try XCTUnwrap(CountingDays([.monday]))
        XCTAssertEqual(TodayCalendar.nextCountingDay(after: try key(2026, 12, 21), countingDays: mondays),
                       try key(2026, 12, 28))
    }

    private func key(_ year: Int, _ month: Int, _ day: Int) throws -> DayKey {
        try XCTUnwrap(DayKey(year: year, month: month, day: day))
    }
}

final class FillStageLayoutTests: XCTestCase {
    func testTheEdgeFollowsTheLevel() {
        XCTAssertEqual(FillStageLayout.edge(level: 0.5, height: 800, header: 100, count: 150, lines: 100), 400)
    }

    func testTheLinesNeverLeaveTheBottom() {
        XCTAssertEqual(FillStageLayout.edge(level: 0.06, height: 800, header: 100, count: 150, lines: 100), 700)
    }

    func testTheCountNeverMeetsTheHeader() {
        XCTAssertEqual(FillStageLayout.edge(level: 0.95, height: 800, header: 100, count: 150, lines: 100), 250)
    }

    func testWhenNothingFitsTheCountWins() {
        XCTAssertEqual(FillStageLayout.edge(level: 0.5, height: 300, header: 100, count: 150, lines: 100), 250)
    }
}

@MainActor
final class TodayCardStackTests: XCTestCase {
    func testOneCardAtATimeMostUrgentFirst() {
        let offers = [offer("outage", .notice), offer("email", .attention), offer("payment", .attention),
                      offer("apps", .action)]
        XCTAssertEqual(TodayCardStack.top(of: offers)?.id, "apps")
        XCTAssertEqual(TodayCardStack.top(of: Array(offers.prefix(3)))?.id, "email")
        XCTAssertEqual(TodayCardStack.top(of: [offer("outage", .notice)])?.id, "outage")
        XCTAssertNil(TodayCardStack.top(of: []))
    }

    private func offer(_ id: String, _ urgency: TodayCardOffer.Urgency) -> TodayCardOffer {
        TodayCardOffer(id: id, urgency: urgency) { EmptyView() }
    }
}

/// Today's states the fixtures can't reach while counting is a stub (#95),
/// rendered directly: at the default text size in light and the largest
/// accessibility size in dark.
@MainActor
final class TodayRenderTests: XCTestCase {
    private let looks: [(ColorScheme, DynamicTypeSize)] = [(.light, .large), (.dark, .accessibility5)]
    private let zone = TimeZone(identifier: "America/Chicago") ?? .gmt

    func testEveryStateRenders() throws {
        let today = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 17))
        let now = Fixture.now(in: zone)
        let counting = state(day: today, count: 3, met: false, phase: .counting)
        let met = state(day: today, count: 7, met: true, phase: .counting)
        let dayOff = state(day: today, count: 2, met: false,
                           phase: .dayOff(back: DayKey(year: 2026, month: 12, day: 18)))
        let end = StreakEnd(lastDay: try XCTUnwrap(DayKey(year: 2026, month: 12, day: 15)),
                            length: 13, best: 31, missed: .yesterday)

        let views: [(String, AnyView)] = [
            ("counting", AnyView(stage(counting, now: now))),
            ("met", AnyView(stage(met, now: now))),
            ("dayOff", AnyView(DayOffView(state: dayOff, now: now, timeZone: zone))),
            ("streakEnded", AnyView(StreakEndedPage(end: end, day: today, now: now, timeZone: zone,
                                                    canStartToday: true, gotIt: {}))),
        ]
        let window = Self.window()
        defer { window.isHidden = true }
        for (name, view) in views {
            for (scheme, size) in looks {
                let host = view.onFixture(.threeOfFive)
                    .environment(\.colorScheme, scheme)
                    .environment(\.dynamicTypeSize, size)
                let controller = UIHostingController(rootView: host)
                window.rootViewController = controller
                controller.view.layoutIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                let fitted = controller.sizeThatFits(in: window.bounds.size)
                XCTAssertGreaterThan(fitted.width, 0, "\(name) \(scheme) \(size)")
                XCTAssertGreaterThan(fitted.height, 0, "\(name) \(scheme) \(size)")
            }
        }
    }

    private func state(day: DayKey, count: Int, met: Bool, phase: TodayState.Phase) -> TodayState {
        var state = TodayState(TodayInput(day: nil, count: count, isGoalMet: met, goal: 5, days: [],
                                          countingDays: .weekdays, endedSeen: nil))
        state.day = day
        state.phase = phase
        state.streak = 13
        return state
    }

    private func stage(_ state: TodayState, now: Date) -> some View {
        FillStage(state: state, replayRecap: {}) {
            TodayHeader(date: TodayDate.weekday(state.day, now: now, timeZone: zone), streak: state.streak,
                        onFill: state.isGoalMet)
        }
    }

    /// A window on the test host's scene, a phone's size.
    private static func window() -> UIWindow {
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: frame)
        window.frame = frame
        window.isHidden = false
        return window
    }
}
