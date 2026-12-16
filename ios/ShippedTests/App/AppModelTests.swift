// AppModelTests.swift
import XCTest
import SharedKit
@testable import Shipped

@MainActor
final class AppModelTests: XCTestCase {
    func testReadsTheFixture() {
        let model = AppModel(source: FakeStore(.twoAccounts))
        XCTAssertEqual(model.screen, .tabs)
        XCTAssertEqual(model.goal, 5)
        XCTAssertEqual(model.accounts.map(\.login), ["mona", "mona-at-acme"])
        XCTAssertNil(model.problem)
        XCTAssertNil(model.loadError)
    }

    func testRemovedAccountsAreLeftOut() {
        let model = AppModel(source: FakeStore(.gitHubNotConnected))
        XCTAssertTrue(model.accounts.isEmpty)
        XCTAssertEqual(model.problem, .gitHubNotConnected)
    }

    func testUpdatesWhenTheStoreChanges() async {
        let store = FakeStore(.threeOfFive)
        let model = AppModel(source: store)
        let watching = Task { await model.watchChanges() }
        defer { watching.cancel() }
        // Let the watch start listening.
        for _ in 0..<10 { await Task.yield() }

        var changed = store.snapshot
        changed.settings.accounts[0].state = .needsReconnect
        store.replace(changed)

        for _ in 0..<100 where model.problem == nil { await Task.yield() }
        XCTAssertEqual(model.problem, .reconnectGitHub)
    }

    func testSavingWritesThroughTheSourceAndReloads() throws {
        let store = FakeStore(.threeOfFive)
        let model = AppModel(source: store)
        var settings = model.settings
        settings.goal = Stamped(7, changedAt: store.now)
        try model.save(.settings(settings))
        XCTAssertEqual(store.snapshot.settings.goal.value, 7)
        XCTAssertEqual(model.goal, 7)
    }

    func testOnboardingStaysUntilItFinishes() throws {
        let store = FakeStore(.notSetUp)
        let model = AppModel(source: store)
        XCTAssertEqual(model.screen, .onboarding)

        // A step writes its result: the flow carries on.
        var device = try XCTUnwrap(model.device)
        device.screenTimeAllowed = true
        try model.save(.device(device))
        XCTAssertEqual(model.screen, .onboarding)

        try model.finishSetup()
        XCTAssertEqual(model.screen, .tabs)
        XCTAssertTrue(store.snapshot.setupFinished)
    }

    func testAFailedReloadKeepsWhatWasShown() {
        let source = FailingSource(Fixture.threeOfFive.snapshot(now: Fixture.now(in: .current), timeZone: .current))
        let model = AppModel(source: source)
        XCTAssertEqual(model.screen, .tabs)
        source.fails = true
        model.reload()
        XCTAssertEqual(model.screen, .tabs)
        XCTAssertEqual(model.goal, 5)
        XCTAssertNotNil(model.loadError)
        source.fails = false
        model.reload()
        XCTAssertNil(model.loadError)
    }

    func testAFailedFirstLoadShowsANewInstall() {
        let model = AppModel(source: FailingSource(nil))
        XCTAssertEqual(model.snapshot, .empty)
        XCTAssertEqual(model.screen, .onboarding)
        XCTAssertNotNil(model.loadError)
    }

    // MARK: Streaks and the year

    /// A model on `fixture`, after `change`.
    private func model(_ fixture: Fixture, change: (inout AppSnapshot) -> Void) -> AppModel {
        let now = Fixture.now(in: .current)
        var snapshot = fixture.snapshot(now: now, timeZone: .current)
        change(&snapshot)
        return AppModel(source: FakeStore(snapshot, now: now, timeZone: .current))
    }

    /// `.yearOfHistory` with a goal of 3, so today's 3 commits meet it, and
    /// the subscription in `status`.
    private func todayMet(subscription status: SubscriptionState.Status) -> AppModel {
        model(.yearOfHistory) { snapshot in
            snapshot.settings.goal = Stamped(3, changedAt: Fixture.now(in: .current))
            snapshot.subscription?.status = status
        }
    }

    func testWorksOutTheStreaksAndTheYearOncePerLoad() {
        let model = AppModel(source: FakeStore(.yearOfHistory))
        XCTAssertEqual(model.streaks?.current?.length, 9)
        XCTAssertEqual(model.streaks?.longest?.length, 31)
        XCTAssertEqual(model.streak, 9)
        XCTAssertEqual(model.year?.total, 1_470)
        XCTAssertEqual(model.year?.days, 351)
    }

    func testMeetingTodaysGoalAddsTodayToTheStreak() {
        let model = todayMet(subscription: .active)
        XCTAssertEqual(model.isGoalMet, true)
        XCTAssertEqual(model.streak, 10)
        XCTAssertEqual(model.streaks?.longest?.length, 31)
    }

    func testTodayDoesNotAddToTheStreakOnceTheSubscriptionHasEnded() {
        let model = todayMet(subscription: .expired)
        XCTAssertEqual(model.isGoalMet, true, "Today's goal is still met")
        XCTAssertEqual(model.streak, 9)
        XCTAssertEqual(model.year?.total, 1_470, "Today's commits still count toward the year")
    }

    func testAPaymentProblemStillAddsTodayToTheStreak() {
        XCTAssertEqual(todayMet(subscription: .gracePeriod).streak, 10)
        XCTAssertEqual(todayMet(subscription: .billingRetry).streak, 10)
    }

    func testOnlyAnEndedSubscriptionStopsTodayAddingToTheStreak() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        func state(_ status: SubscriptionState.Status) -> SubscriptionState {
            SubscriptionState(status: status, checkedAt: now)
        }
        XCTAssertTrue(AppModel.todayAddsToStreak(isGoalMet: true, subscription: state(.active)))
        XCTAssertTrue(AppModel.todayAddsToStreak(isGoalMet: true, subscription: state(.gracePeriod)))
        XCTAssertTrue(AppModel.todayAddsToStreak(isGoalMet: true, subscription: state(.billingRetry)))
        XCTAssertTrue(AppModel.todayAddsToStreak(isGoalMet: true, subscription: nil))
        XCTAssertFalse(AppModel.todayAddsToStreak(isGoalMet: true, subscription: state(.expired)))
        XCTAssertFalse(AppModel.todayAddsToStreak(isGoalMet: false, subscription: state(.active)))
        XCTAssertFalse(AppModel.todayAddsToStreak(isGoalMet: nil, subscription: state(.active)))
    }

    func testTheStreakFollowsAChangeInTheStore() async {
        let store = FakeStore(.yearOfHistory)
        let model = AppModel(source: store)
        let watching = Task { await model.watchChanges() }
        defer { watching.cancel() }
        for _ in 0..<10 { await Task.yield() }

        var changed = store.snapshot
        changed.subscription?.status = .expired
        changed.settings.goal = Stamped(3, changedAt: store.now)
        store.replace(changed)
        for _ in 0..<100 where model.isGoalMet != true { await Task.yield() }
        XCTAssertEqual(model.streak, 9)

        changed.subscription?.status = .active
        store.replace(changed)
        for _ in 0..<100 where model.streak != 10 { await Task.yield() }
        XCTAssertEqual(model.streak, 10)
    }

    // MARK: Keeping time

    func testTheNextTickIsTheNextQuarterHour() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let thursday = FixtureCalendar(timeZone: zone)
        let time = thursday.date(daysBeforeToday: 0, hour: 14)
        let today = try DayBoundary.day(containing: time, dayEnd: .fourAM, timeZone: zone)
        XCTAssertEqual(AppModel.nextTick(after: time, today: today), thursday.date(daysBeforeToday: 0, hour: 14, minute: 15))
        let later = thursday.date(daysBeforeToday: 0, hour: 16, minute: 52)
        XCTAssertEqual(AppModel.nextTick(after: later, today: today), thursday.date(daysBeforeToday: 0, hour: 17))
        let beforeTheEnd = thursday.date(daysBeforeToday: -1, hour: 3, minute: 50)
        XCTAssertEqual(AppModel.nextTick(after: beforeTheEnd, today: today), today.end)
    }

    func testTheNextTickFollowsADayEndOffTheQuarterHour() throws {
        // In Kathmandu, 5:45 ahead of UTC, quarter hours still fall on the
        // clock's quarter hours.
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Kathmandu"))
        let thursday = FixtureCalendar(timeZone: zone)
        let dayEnd = try XCTUnwrap(DayEnd(minutesAfterMidnight: 4 * 60 + 10))
        let afterOne = thursday.date(daysBeforeToday: -1, hour: 1, minute: 2)
        let today = try DayBoundary.day(containing: afterOne, dayEnd: dayEnd, timeZone: zone)
        // Three hours before the day ends.
        XCTAssertEqual(AppModel.nextTick(after: afterOne, today: today), thursday.date(daysBeforeToday: -1, hour: 1, minute: 10))
        let afterFour = thursday.date(daysBeforeToday: -1, hour: 4, minute: 2)
        XCTAssertEqual(AppModel.nextTick(after: afterFour, today: today), today.end)
        let onTheEndsQuarter = thursday.date(daysBeforeToday: 0, hour: 11, minute: 55)
        XCTAssertEqual(AppModel.nextTick(after: onTheEndsQuarter, today: today), thursday.date(daysBeforeToday: 0, hour: 12))
        let beforeNoon = thursday.date(daysBeforeToday: 0, hour: 11, minute: 50)
        XCTAssertEqual(AppModel.nextTick(after: beforeNoon, today: today), onTheEndsQuarter)
    }

    func testTheNextTickAfterTheDaysEndIsTheNextQuarterHour() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let thursday = FixtureCalendar(timeZone: zone)
        let time = thursday.date(daysBeforeToday: 0, hour: 14, minute: 5)
        let yesterday = try DayBoundary.day(containing: thursday.date(daysBeforeToday: 1, hour: 14),
                                            dayEnd: .fourAM, timeZone: zone)
        XCTAssertEqual(AppModel.nextTick(after: time, today: yesterday), thursday.date(daysBeforeToday: 0, hour: 14, minute: 15))
    }

    func testTheClockMovesPastTheDaysEndWithoutAStoreChange() async throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let fixtureNow = Fixture.now(in: zone)
        let day = try DayBoundary.day(containing: fixtureNow, dayEnd: .fourAM, timeZone: zone)
        let source = ClockSource(Fixture.threeOfFive.snapshot(now: fixtureNow, timeZone: zone),
                                 now: day.end.addingTimeInterval(-10 * 60), timeZone: zone)
        let model = AppModel(source: source, sleep: { try source.sleep($0, times: 1) })
        XCTAssertEqual(model.todayInterval, day)

        await model.keepTime()

        XCTAssertEqual(source.waits.count, 1)
        XCTAssertEqual(source.waits.first ?? 0, 10 * 60 + AppModel.tickMargin, accuracy: 0.001)
        XCTAssertEqual(model.now, source.now)
        XCTAssertGreaterThan(model.now, day.end)
        XCTAssertEqual(model.todayInterval?.start, day.end)
        XCTAssertNotEqual(model.todayInterval?.day, day.day)
        XCTAssertEqual(model.today?.day, model.todayInterval?.day)
    }

    func testANewDayEndMovesTheNextTick() async throws {
        let store = FakeStore(.threeOfFive)
        let waits = WaitLog()
        let model = AppModel(source: store, sleep: { duration in
            waits.record(duration)
            try await Task.sleep(for: .seconds(3600))
        })
        let clock = Task { await model.keepTime() }
        defer { clock.cancel() }
        for _ in 0..<100 where waits.seconds.isEmpty { await Task.yield() }
        // 2 PM: the next quarter hour.
        XCTAssertEqual(waits.seconds, [15 * 60 + AppModel.tickMargin])

        // The day now ends at 2:10 PM, before the tick it was waiting for.
        var settings = model.settings
        settings.dayEnd = Stamped(try XCTUnwrap(DayEnd(minutesAfterMidnight: 14 * 60 + 10)), changedAt: store.now)
        try model.save(.settings(settings))

        for _ in 0..<100 where waits.seconds.count < 2 { await Task.yield() }
        XCTAssertEqual(waits.seconds.last, 10 * 60 + AppModel.tickMargin)
    }

    func testAFixturesClockStandsStill() async {
        let store = FakeStore(.threeOfFive)
        let ticks = TickCounter(limit: 3)
        let model = AppModel(source: store, sleep: { _ in try ticks.tick() })
        let interval = model.todayInterval

        await model.keepTime()

        XCTAssertEqual(ticks.count, 4)
        XCTAssertEqual(model.now, store.now)
        XCTAssertEqual(model.todayInterval, interval)
    }

}

/// A source whose clock moves only when the model sleeps on it.
@MainActor
private final class ClockSource: AppDataSource {
    let data: AppSnapshot
    private(set) var now: Date
    let timeZone: TimeZone
    /// Every wait the model asked for, in seconds.
    private(set) var waits: [TimeInterval] = []

    init(_ data: AppSnapshot, now: Date, timeZone: TimeZone) {
        self.data = data
        self.now = now
        self.timeZone = timeZone
    }

    /// Moves the clock on by `duration`, the first `times` times; after
    /// that, ends the wait as a cancelled task would.
    func sleep(_ duration: Duration, times: Int) throws {
        guard waits.count < times else { throw CancellationError() }
        let seconds = duration / .seconds(1)
        waits.append(seconds)
        now = now.addingTimeInterval(seconds)
    }

    func load() throws -> AppSnapshot { data }
    func save(_ change: StoreChange) throws {}
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func refresh() async {}
}

/// The waits a model asked for, in seconds.
@MainActor
private final class WaitLog {
    private(set) var seconds: [TimeInterval] = []
    func record(_ duration: Duration) { seconds.append(duration / .seconds(1)) }
}

/// Lets a sleep return at once `limit` times, then cancels it.
@MainActor
private final class TickCounter {
    let limit: Int
    private(set) var count = 0
    init(limit: Int) { self.limit = limit }

    func tick() throws {
        count += 1
        if count > limit { throw CancellationError() }
    }
}

/// Fails while `fails` is set, or always when it has no data.
@MainActor
private final class FailingSource: AppDataSource {
    struct Failure: Error {}
    let data: AppSnapshot?
    var fails = false
    init(_ data: AppSnapshot?) { self.data = data }
    var now: Date { Date(timeIntervalSince1970: 0) }
    var timeZone: TimeZone { .current }
    func load() throws -> AppSnapshot {
        guard !fails, let data else { throw Failure() }
        return data
    }
    func save(_ change: StoreChange) throws { throw Failure() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func refresh() async {}
}
