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
        let state = TodayState(input(.firstDay))
        XCTAssertEqual(state.phase, .counting)
        XCTAssertEqual(state.count, 0)
        XCTAssertEqual(state.goal, 3)
        XCTAssertFalse(state.isGoalMet)
        XCTAssertEqual(state.streak, 0)
        XCTAssertNil(state.ended)
    }

    func testThreeOfFiveFillsPartway() throws {
        let state = TodayState(input(.threeOfFive))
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
        let state = TodayState(input(.goalMet))
        XCTAssertTrue(state.isGoalMet)
        XCTAssertEqual(state.count, 5)
        XCTAssertEqual(state.streak, 10)
        XCTAssertEqual(state.fillLevel, 1)
    }

    func testACountAboveTheGoalKeepsCounting() throws {
        let state = TodayState(input(.sevenOfFive))
        XCTAssertTrue(state.isGoalMet)
        XCTAssertEqual(state.count, 7)
        XCTAssertEqual(state.goal, 5)
        XCTAssertEqual(state.streak, 10)
        XCTAssertEqual(state.fillLevel, 1)
    }

    func testDayOffSaysWhenLockingStartsAgainAndKeepsTheStreak() throws {
        let state = TodayState(input(.dayOff))
        XCTAssertEqual(state.phase, .dayOff(back: DayKey(year: 2026, month: 12, day: 18)))
        XCTAssertEqual(state.streak, 9)
        XCTAssertNil(state.ended)
    }

    func testTodaysKindDecidesTheDayOff() throws {
        let counting = input(.threeOfFive)
        XCTAssertEqual(counting.kind, .counting)
        XCTAssertEqual(TodayState(counting).phase, .counting)
        XCTAssertEqual(input(.dayOff).kind, .dayOff)

        // The kind wins over the counting days: Today doesn't check them itself.
        var off = counting
        off.kind = .dayOff
        XCTAssertEqual(TodayState(off).phase, .dayOff(back: DayKey(year: 2026, month: 12, day: 18)))
        var on = input(.dayOff)
        on.kind = .counting
        XCTAssertEqual(TodayState(on).phase, .counting)
    }

    func testALapsedTodayStillShowsAsACountingDay() throws {
        let lapsed = input(.threeOfFive) {
            $0.subscription = SubscriptionState(status: .expired, checkedAt: Fixture.now(in: zone))
        }
        XCTAssertEqual(lapsed.kind, .lapsed)
        let state = TodayState(lapsed)
        XCTAssertEqual(state.phase, .counting)
        XCTAssertEqual(state.count, 3)
        XCTAssertEqual(state.streak, 9)
        // What a lapsed day offers is #124's call; until then, as a counting day.
        XCTAssertTrue(state.canStartStreakToday)
    }

    func testCommitsOnADayOffStillShow() throws {
        var dayOff = input(.dayOff)
        dayOff.count = 2
        let state = TodayState(dayOff)
        XCTAssertEqual(state.count, 2)
        XCTAssertEqual(state.phase, .dayOff(back: DayKey(year: 2026, month: 12, day: 18)))
    }

    func testTheNextCountingDaySkipsDaysOffIntoTheNextWeek() throws {
        let friday = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 18))
        XCTAssertEqual(TodayState.nextCountingDay(after: friday, countingDays: .weekdays),
                       DayKey(year: 2026, month: 12, day: 21))
        let monday = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 21))
        let mondays = try XCTUnwrap(CountingDays([.monday]))
        XCTAssertEqual(TodayState.nextCountingDay(after: monday, countingDays: mondays),
                       DayKey(year: 2026, month: 12, day: 28))
        let lastDay = try XCTUnwrap(DayKey(year: 9999, month: 12, day: 31))
        XCTAssertNil(TodayState.nextCountingDay(after: lastDay, countingDays: .weekdays))
    }

    func testStreakEndedShowsTheStreakAndTheBest() throws {
        let state = TodayState(input(.streakEnded))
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
        let seen = input(.streakEnded) {
            $0.syncedMarkers.streakEndedSeen = Stamped(DayKey(year: 2026, month: 12, day: 15),
                                                       changedAt: Fixture.now(in: zone))
        }
        XCTAssertNil(TodayState(seen).ended)
    }

    func testStreakEndedNamesAMissedDayInTheLastWeek() throws {
        let friday = input(.streakEnded, daysLater: 1)
        let end = try XCTUnwrap(TodayState(friday).ended)
        XCTAssertEqual(end.missed, .on(try XCTUnwrap(DayKey(year: 2026, month: 12, day: 16))))

        let later = input(.streakEnded, daysLater: 11)
        XCTAssertEqual(try XCTUnwrap(TodayState(later).ended).missed, .earlier)
    }

    func testAnEndedStreakShorterThanTheBestSaysTheBest() throws {
        // Missed 14 days ago (an 18-day run before it) and again yesterday
        // (a 8-day run): the best is still 18.
        let end = try XCTUnwrap(TodayState(input(.threeOfFive) { snapshot in
            let yesterday = snapshot.days.count - 2
            let closedAt = snapshot.days[yesterday].close?.closedAt ?? .distantPast
            snapshot.days[yesterday].close = DayClose(goal: 5, counted: 2, kind: .counting, closedAt: closedAt)
        }).ended)
        XCTAssertEqual(end.length, 8)
        XCTAssertEqual(end.best, 18)
        XCTAssertFalse(end.wasTheBest)
    }

    func testShippingTodayCanStartAStreakOnlyOnAnUnmetCountingDay() throws {
        XCTAssertTrue(TodayState(input(.streakEnded)).canStartStreakToday)
        XCTAssertFalse(TodayState(input(.goalMet)).canStartStreakToday)
        XCTAssertFalse(TodayState(input(.dayOff)).canStartStreakToday)
    }

    func testACountAtTheGoalBeforeItIsMetStaysBelowTheMetLevel() throws {
        var reached = input(.goalMet)
        reached.isGoalMet = false
        let state = TodayState(reached)
        XCTAssertEqual(state.fillLevel, TodayState.highestUnmetLevel)
    }

    func testWithoutTodaysDayItShowsTheCountAsItStands() {
        let state = TodayState(TodayInput(day: nil, kind: nil, count: nil, isGoalMet: nil, goal: 5,
                                          countingDays: .weekdays, streaks: nil))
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

    func testAnEndedSubscriptionKeepsTodayOutOfTheStreakAsYouDoes() {
        let state = TodayState(input(.goalMet) {
            $0.subscription = SubscriptionState(status: .expired, checkedAt: Fixture.now(in: zone))
        })
        XCTAssertTrue(state.isGoalMet)
        XCTAssertEqual(state.streak, 9)
    }

    /// The input the model gives on `fixture`, after `change` edits its
    /// data, `daysLater` days after the fixtures' Thursday.
    private func input(_ fixture: Fixture, daysLater: Int = 0,
                       _ change: (inout AppSnapshot) -> Void = { _ in }) -> TodayInput {
        let now = Fixture.now(in: zone)
        var snapshot = fixture.snapshot(now: now, timeZone: zone)
        change(&snapshot)
        let later = FixtureCalendar(timeZone: zone).date(daysBeforeToday: -daysLater, hour: 14)
        return TodayInput(model: AppModel(source: FakeStore(snapshot, now: later, timeZone: zone)))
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

/// When Today's lines may promise that meeting the goal opens the apps:
/// only while the lock's last decision has them shut, or open for the
/// goal itself (#410).
@MainActor
final class TodayLinesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_516_000) // 2026-12-17 14:00 GMT

    func testAppsOpenForAnotherReasonAreAlreadyOpen() {
        for reason in LockReason.allCases where !reason.isLocked && reason != .goalMet {
            XCTAssertTrue(open(LockOutcome(reason: reason)), "\(reason)")
            XCTAssertTrue(open(LockOutcome(reason: reason, until: now.addingTimeInterval(60))), "\(reason)")
        }
    }

    func testLockedOrOpenForTheGoalPromisesTheApps() {
        XCTAssertFalse(open(nil), "no decision yet")
        XCTAssertFalse(open(LockOutcome(reason: .goalNotMet, until: now.addingTimeInterval(3600))))
        XCTAssertFalse(open(LockOutcome(reason: .reconnect, until: now.addingTimeInterval(3600))))
        XCTAssertFalse(open(LockOutcome(reason: .goalMet, until: now.addingTimeInterval(3600))))
    }

    func testADecisionThatRanOutSaysNothingAboutNow() {
        XCTAssertFalse(open(LockOutcome(reason: .passRunning, until: now)))
        XCTAssertFalse(open(LockOutcome(reason: .dayOff, until: now.addingTimeInterval(-60))))
    }

    func testUnreadablePicksLeaveTheAppsOpen() {
        let zone = TimeZone(identifier: "America/Chicago") ?? .gmt
        func reading(_ fixture: Fixture) -> Bool {
            let model = AppModel(source: FakeStore(fixture, timeZone: zone))
            return TodayLinesView.appsAlreadyOpen(lastLock: model.deviceMarkers.lastLock, now: model.now)
        }
        XCTAssertTrue(reading(.appsUnreadable))
        XCTAssertFalse(reading(.threeOfFive))
    }

    private func open(_ lastLock: LockOutcome?) -> Bool {
        TodayLinesView.appsAlreadyOpen(lastLock: lastLock, now: now)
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
        var state = TodayState(TodayInput(day: nil, kind: nil, count: count, isGoalMet: met, goal: 5,
                                          countingDays: .weekdays, streaks: nil))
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
