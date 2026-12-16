// ReviewPromptTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// Each rule of #68: when Shipped asks for an App Store rating.
final class ReviewPromptTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_500_000)
    private let day: TimeInterval = 24 * 60 * 60

    /// Due, unless a test changes one input.
    private func isDue(metDays: Int = 3, lastAskedAt: Date? = nil, passUsedToday: Bool = false,
                       setUpToday: Bool = false, lastAskedVersion: String? = nil, version: String = "1.0") -> Bool {
        ReviewPrompt.isDue(metDays: metDays, lastAskedAt: lastAskedAt, passUsedToday: passUsedToday,
                           setUpToday: setUpToday, lastAskedVersion: lastAskedVersion, version: version, now: now)
    }

    // MARK: Eligibility

    func testAsksFromTheThirdMetDay() {
        XCTAssertTrue(isDue(metDays: 3))
        XCTAssertTrue(isDue(metDays: 40))
    }

    func testNotBeforeTheThirdMetDay() {
        XCTAssertFalse(isDue(metDays: 0))
        XCTAssertFalse(isDue(metDays: 1))
        XCTAssertFalse(isDue(metDays: 2))
    }

    func testNeverOnTheDayThisDeviceWasSetUp() {
        XCTAssertFalse(isDue(metDays: 30, setUpToday: true))
    }

    func testNeverOnAPassDay() {
        XCTAssertFalse(isDue(passUsedToday: true))
    }

    func testNeverWithinFourteenDaysOfTheLastAsk() {
        XCTAssertFalse(isDue(lastAskedAt: now.addingTimeInterval(-day), lastAskedVersion: "0.9"))
        XCTAssertFalse(isDue(lastAskedAt: now.addingTimeInterval(-14 * day + 1), lastAskedVersion: "0.9"))
        XCTAssertTrue(isDue(lastAskedAt: now.addingTimeInterval(-14 * day), lastAskedVersion: "0.9"))
    }

    func testALastAskInTheFutureWaitsToo() {
        XCTAssertFalse(isDue(lastAskedAt: now.addingTimeInterval(day)))
    }

    func testNeverTwiceForOneAppVersion() {
        XCTAssertFalse(isDue(lastAskedAt: now.addingTimeInterval(-90 * day), lastAskedVersion: "1.0", version: "1.0"))
        XCTAssertTrue(isDue(lastAskedAt: now.addingTimeInterval(-90 * day), lastAskedVersion: "1.0", version: "1.1"))
    }

    // MARK: Days met

    private let today = DayKey(year: 2026, month: 12, day: 17)!

    private func record(daysBefore: Int, close: DayClose? = nil, met: Bool = false) -> DayRecord {
        DayRecord(day: today.adding(days: -daysBefore)!, goalMetAt: met ? now : nil, close: close)
    }

    private func close(counted: Int, kind: DayKind = .counting) -> DayClose {
        DayClose(goal: 3, counted: counted, kind: kind, closedAt: now)
    }

    func testMetDaysCountsPastDaysByTheirClose() {
        let days = [
            record(daysBefore: 4, close: close(counted: 3)),
            record(daysBefore: 3, close: close(counted: 1)),
            // A day off with enough commits wasn't a met day.
            record(daysBefore: 2, close: close(counted: 5, kind: .dayOff), met: true),
            // Not closed yet: whether its goal was met.
            record(daysBefore: 1, met: true),
        ]
        XCTAssertEqual(ReviewPrompt.metDays(days, today: today, todayMet: false), 2)
    }

    func testMetDaysCountsTodayOnlyWhenMet() {
        let days = [record(daysBefore: 1, met: true), record(daysBefore: 0, met: true)]
        XCTAssertEqual(ReviewPrompt.metDays(days, today: today, todayMet: true), 2)
        XCTAssertEqual(ReviewPrompt.metDays(days, today: today, todayMet: false), 1)
    }

    func testMetDaysLeavesOutDaysAfterToday() {
        let days = [record(daysBefore: -1, met: true)]
        XCTAssertEqual(ReviewPrompt.metDays(days, today: today, todayMet: false), 0)
    }

    // MARK: Pass days

    private func pass(startingAt start: Date) -> PassUse {
        PassUse(week: today, startedAt: start, endsAt: start.addingTimeInterval(60 * 60))
    }

    func testAPassDuringTheDayCounts() {
        let interval = DayInterval(day: today, start: now, end: now.addingTimeInterval(day))
        XCTAssertTrue(ReviewPrompt.passUsed([pass(startingAt: now.addingTimeInterval(3600))], during: interval))
        // Started before the day end, still running into today.
        XCTAssertTrue(ReviewPrompt.passUsed([pass(startingAt: now.addingTimeInterval(-1800))], during: interval))
    }

    func testAPassOnAnotherDayDoesNot() {
        let interval = DayInterval(day: today, start: now, end: now.addingTimeInterval(day))
        XCTAssertFalse(ReviewPrompt.passUsed([], during: interval))
        XCTAssertFalse(ReviewPrompt.passUsed([pass(startingAt: now.addingTimeInterval(-3600))], during: interval))
        XCTAssertFalse(ReviewPrompt.passUsed([pass(startingAt: now.addingTimeInterval(day))], during: interval))
    }
}

/// The device's own record of asking.
final class ReviewPromptLogTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ReviewPromptLogTests"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testKeepsTheFirstTimeItThoughtAboutAsking() {
        let log = ReviewPromptLog(defaults: defaults)
        let first = Date(timeIntervalSince1970: 1_797_500_000)
        XCTAssertEqual(log.firstConsidered(now: first), first)
        XCTAssertEqual(log.firstConsidered(now: first.addingTimeInterval(86_400)), first)
    }

    func testRemembersTheVersionItAskedOn() {
        let log = ReviewPromptLog(defaults: defaults)
        XCTAssertNil(log.askedVersion)
        log.recordAsk(version: "1.2")
        XCTAssertEqual(ReviewPromptLog(defaults: defaults).askedVersion, "1.2")
    }
}

/// The model's inputs, on fixtures.
@MainActor
final class ReviewPromptModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ReviewPromptModelTests"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// A log on a device set up a week before the fixture's now.
    private func log(for store: FakeStore) -> ReviewPromptLog {
        let log = ReviewPromptLog(defaults: defaults)
        _ = log.firstConsidered(now: store.now.addingTimeInterval(-7 * 86_400))
        return log
    }

    func testDueAfterTheGoalWithHistory() {
        let store = FakeStore(.goalMet)
        XCTAssertTrue(AppModel(source: store).reviewIsDue(log: log(for: store), version: "1.0"))
    }

    func testNotOnTheFirstMetDay() {
        let store = FakeStore(.goalMetFirstDay)
        XCTAssertFalse(AppModel(source: store).reviewIsDue(log: log(for: store), version: "1.0"))
    }

    func testNotTheFirstTimeThisDeviceThinksAboutIt() {
        let store = FakeStore(.goalMet)
        let fresh = ReviewPromptLog(defaults: defaults)
        XCTAssertFalse(AppModel(source: store).reviewIsDue(log: fresh, version: "1.0"))
    }

    func testNotOnAPassDay() {
        let store = FakeStore(.goalMet)
        var snapshot = store.snapshot
        let started = store.now.addingTimeInterval(-2 * 60 * 60)
        snapshot.passUses = [PassUse(week: snapshot.days[snapshot.days.count - 1].day, startedAt: started,
                                     endsAt: started.addingTimeInterval(60 * 60))]
        store.replace(snapshot)
        XCTAssertFalse(AppModel(source: store).reviewIsDue(log: log(for: store), version: "1.0"))
    }

    func testNotSoonAfterAnAskOnAnotherDevice() {
        let store = FakeStore(.goalMet)
        var snapshot = store.snapshot
        snapshot.syncedMarkers.lastReviewPromptAt = store.now.addingTimeInterval(-3 * 86_400)
        store.replace(snapshot)
        XCTAssertFalse(AppModel(source: store).reviewIsDue(log: log(for: store), version: "1.0"))
    }

    func testNotAgainOnTheSameVersion() {
        let store = FakeStore(.goalMet)
        let asked = log(for: store)
        asked.recordAsk(version: "1.0")
        XCTAssertFalse(AppModel(source: store).reviewIsDue(log: asked, version: "1.0"))
        XCTAssertTrue(AppModel(source: store).reviewIsDue(log: asked, version: "1.1"))
    }
}
