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

    func testARefusedDeviceSaveIsTriedAgainOnce() throws {
        let once = RefusingSource(FakeStore(.threeOfFive), refusals: 1)
        try AppModel(source: once).changeDevice { $0.notifyOnThisDevice = false }
        XCTAssertEqual(once.saves, 2)
        XCTAssertEqual(once.store.snapshot.device?.notifyOnThisDevice, false)

        let twice = RefusingSource(FakeStore(.threeOfFive), refusals: 2)
        XCTAssertThrowsError(try AppModel(source: twice).changeDevice { $0.notifyOnThisDevice = false }) { error in
            XCTAssertTrue(error is StoreSource.ChangedElsewhere)
        }
        XCTAssertEqual(twice.saves, 2)
        XCTAssertEqual(twice.store.snapshot.device?.notifyOnThisDevice, true)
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

    func testWorksOutTheStreaksAndTheYearOncePerLoad() {
        for zone in ["America/Chicago", "Pacific/Auckland", "UTC"].compactMap(TimeZone.init(identifier:)) {
            let model = AppModel(source: FakeStore(.yearOfHistory, timeZone: zone))
            XCTAssertEqual(model.streaks?.current?.length, 9, "\(zone)")
            XCTAssertEqual(model.streaks?.longest?.length, 31, "\(zone)")
            XCTAssertEqual(model.streak, 9, "\(zone)")
            // 1,467 before today and 3 today, over January 1 to December 17.
            XCTAssertEqual(model.year?.total, 1_470, "\(zone)")
            XCTAssertEqual(model.year?.days, 351, "\(zone)")
        }
    }

    func testStartingFreshHidesTheDaysBeforeIt() throws {
        let store = FakeStore(.yearOfHistory)
        let model = AppModel(source: store)
        XCTAssertEqual(model.days, store.snapshot.days, "With no marker every day shows")
        let (streaks, year) = (model.streaks, model.year)

        // Thursday, December 17, started fresh on Monday: 5, 7 and 6
        // commits since, and 3 today.
        let monday = try XCTUnwrap(DayKey(rawValue: "2026-12-14"))
        try model.save(startFresh(from: monday, in: store))
        XCTAssertEqual(model.days.map(\.day.rawValue), ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17"])
        XCTAssertEqual(model.streak, 3)
        XCTAssertEqual(model.streaks?.longest?.length, 3)
        XCTAssertEqual(model.year?.total, 21)
        XCTAssertEqual(model.year?.days, 4)
        let today = try XCTUnwrap(model.todayInterval?.day)
        let history = HistoryGrid(records: model.days, today: today, firstWeekday: .sunday)
        XCTAssertEqual(history.firstDay, monday)
        XCTAssertEqual(history.weekStarts.count, 1)
        XCTAssertEqual(model.snapshot.days.count, 351, "Hidden, not deleted")

        // Undoing it shows them again.
        try model.save(startFresh(from: nil, in: store))
        XCTAssertEqual(model.days, store.snapshot.days)
        XCTAssertEqual(model.streaks, streaks)
        XCTAssertEqual(model.year, year)
    }

    func testStartingFreshHidesAnEndedStreak() throws {
        let store = FakeStore(.streakEnded)
        let model = AppModel(source: store)
        XCTAssertNotNil(model.streaks?.ended)
        try model.save(startFresh(from: model.todayInterval?.day, in: store))
        XCTAssertNil(model.streaks?.ended)
    }

    func testStartingFreshHidesWhatTheRecapComparesWith() throws {
        let store = FakeStore(.goalMetThirty)
        let model = AppModel(source: store)
        XCTAssertFalse(model.recapContent.pages.isEmpty)
        try model.save(startFresh(from: model.todayInterval?.day, in: store))
        XCTAssertEqual(model.streak, 1, "Today alone")
        XCTAssertEqual(model.recapContent.total, 30)
        XCTAssertEqual(model.recapContent.pages, [])
    }

    func testTodayShowsWhenItFallsBeforeTheMarker() throws {
        // Started fresh "tomorrow", then flew west into the day before.
        let store = FakeStore(.threeOfFive)
        let model = AppModel(source: store)
        let today = try XCTUnwrap(model.todayInterval?.day)
        try model.save(startFresh(from: today.adding(days: 1), in: store))
        XCTAssertEqual(model.days.map(\.day), [today])
        XCTAssertEqual(model.todayCount, 3)
        XCTAssertEqual(model.year?.total, 3)
        XCTAssertEqual(model.streak, 0)
    }

    /// Hides the days before `day`, or none.
    private func startFresh(from day: DayKey?, in store: FakeStore) -> StoreChange {
        var markers = store.snapshot.syncedMarkers
        markers.startFresh = Stamped(day, changedAt: store.now)
        return .syncedMarkers(markers)
    }

    func testTodayAddsToTheStreakOnlyWhileItCounts() async {
        let store = FakeStore(.yearOfHistory)
        let model = AppModel(source: store)
        let watching = Task { await model.watchChanges() }
        defer { watching.cancel() }
        for _ in 0..<10 { await Task.yield() }

        // A goal of 3 is met by today's 3 commits.
        var changed = store.snapshot
        changed.settings.goal = Stamped(3, changedAt: store.now)
        changed.subscription?.status = .expired
        store.replace(changed)
        for _ in 0..<100 where model.isGoalMet != true { await Task.yield() }
        XCTAssertEqual(model.streak, 9)
        XCTAssertEqual(model.year?.total, 1_470, "Today's commits still count toward the year")

        XCTAssertEqual(model.todayKind, .lapsed)

        // Billing retry comes after Apple's grace period: lapsed too.
        changed.subscription?.status = .billingRetry
        store.replace(changed)
        for _ in 0..<100 where model.snapshot.subscription?.status != .billingRetry { await Task.yield() }
        XCTAssertEqual(model.todayKind, .lapsed)
        XCTAssertEqual(model.streak, 9)

        changed.subscription?.status = .active
        store.replace(changed)
        for _ in 0..<100 where model.streak != 10 { await Task.yield() }
        XCTAssertEqual(model.todayKind, .counting)
        XCTAssertEqual(model.streak, 10)
        XCTAssertEqual(model.streaks?.longest?.length, 31)
    }

    func testTodaysKindFollowsTheLocksReadingOfTheSubscription() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let thursday = FixtureCalendar(timeZone: zone)
        let now = thursday.date(daysBeforeToday: 0, hour: 14)
        let today = thursday.day(daysBeforeToday: 0)
        let settings = UserSettings.initial
        XCTAssertTrue(settings.countingDays.value.days.contains(today.weekday))
        func kind(_ status: SubscriptionState.Status?, expires: Date? = nil, graceEnds: Date? = nil) -> DayKind {
            let state = status.map {
                SubscriptionState(status: $0, expiresAt: expires, gracePeriodEndsAt: graceEnds, checkedAt: now)
            }
            return AppModel.kind(of: today, settings: settings, subscription: state, now: now)
        }
        let past = now.addingTimeInterval(-3600)
        let later = now.addingTimeInterval(3600)

        XCTAssertEqual(kind(nil), .counting, "No state yet isn't known to have ended")
        XCTAssertEqual(kind(.trial), .counting)
        XCTAssertEqual(kind(.active, expires: past), .counting, "A renewal not read yet still works")
        XCTAssertEqual(kind(.gracePeriod, graceEnds: later), .counting)
        XCTAssertEqual(kind(.gracePeriod, graceEnds: past), .lapsed)
        XCTAssertEqual(kind(.billingRetry, expires: past), .lapsed)
        XCTAssertEqual(kind(.expired, expires: past), .lapsed)
        XCTAssertEqual(kind(SubscriptionState.Status.none), .lapsed, "Never subscribed")
    }

    func testADayOffStaysADayOffWhenTheSubscriptionHasLapsed() throws {
        let store = FakeStore(.subscriptionEnded)
        let model = AppModel(source: store)
        XCTAssertEqual(model.todayKind, .lapsed)

        // A day off wins over a lapsed subscription (`DayProgress.kind`).
        let today = try XCTUnwrap(model.todayInterval?.day)
        var changed = store.snapshot
        XCTAssertEqual(today.weekday, .thursday)
        changed.settings.countingDays = Stamped(try XCTUnwrap(CountingDays([.monday])), changedAt: store.now)
        store.replace(changed)
        model.reload()
        XCTAssertEqual(model.todayKind, .dayOff)
    }

    func testTheFixturesTodayKinds() {
        XCTAssertEqual(AppModel(source: FakeStore(.threeOfFive)).todayKind, .counting)
        XCTAssertEqual(AppModel(source: FakeStore(.dayOff)).todayKind, .dayOff)
    }

    func testCarriesAFixturesPlan() throws {
        XCTAssertEqual(AppModel(source: FakeStore(.threeOfFive)).plan, .yearly)
        let zone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let now = Fixture.now(in: zone)
        var snapshot = Fixture.threeOfFive.snapshot(now: now, timeZone: zone)
        snapshot.plan = .lifetime
        XCTAssertEqual(AppModel(source: FakeStore(snapshot, now: now, timeZone: zone)).plan, .lifetime)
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

/// A fixture whose first `refusals` saves are refused as stale.
@MainActor
private final class RefusingSource: AppDataSource {
    let store: FakeStore
    private var refusals: Int
    private(set) var saves = 0
    init(_ store: FakeStore, refusals: Int) {
        self.store = store
        self.refusals = refusals
    }
    var now: Date { store.now }
    var timeZone: TimeZone { store.timeZone }
    func load() throws -> AppSnapshot { try store.load() }
    func save(_ change: StoreChange) throws {
        saves += 1
        guard refusals == 0 else {
            refusals -= 1
            throw StoreSource.ChangedElsewhere()
        }
        try store.save(change)
    }
    func changes() -> AsyncStream<Void> { store.changes() }
    func refresh() async {}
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
