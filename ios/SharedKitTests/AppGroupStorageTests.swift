// AppGroupStorageTests.swift
import XCTest
@testable import SharedKit

final class AppGroupStorageTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "AppGroupStorageTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testGoalRoundTrip() {
        let storage = AppGroupStorage(defaults: defaults)
        let goal = Goal(commits: 4, prsClosed: 2, issuesClosed: nil, combiner: .any)
        storage.goal = goal
        XCTAssertEqual(storage.goal, goal)
    }

    func testFilterRoundTrip() {
        let storage = AppGroupStorage(defaults: defaults)
        let filter = Filter(includeOrgs: ["acme"],
                            excludeOrgs: ["spam"],
                            includeRepos: ["acme/widget"],
                            excludeRepos: ["acme/secret"])
        storage.filter = filter
        XCTAssertEqual(storage.filter, filter)
    }

    func testDailyProgressRoundTrip() {
        let storage = AppGroupStorage(defaults: defaults)
        let progress = DailyProgress(date: Date(timeIntervalSince1970: 1_700_000_000),
                                     commits: 1,
                                     prsClosed: 2,
                                     issuesClosed: 3,
                                     unlockedAt: Date(timeIntervalSince1970: 1_700_000_100))
        storage.dailyProgress = progress
        XCTAssertEqual(storage.dailyProgress, progress)
    }

    func testUserLoginRoundTrip() {
        let storage = AppGroupStorage(defaults: defaults)
        XCTAssertNil(storage.userLogin)
        storage.userLogin = "alice"
        XCTAssertEqual(storage.userLogin, "alice")
    }

    func testMissingValuesYieldDefaults() {
        let storage = AppGroupStorage(defaults: defaults)
        XCTAssertEqual(storage.goal, Goal.default)
        XCTAssertEqual(storage.filter, Filter.empty)
        XCTAssertEqual(storage.resetTimeOfDayMinutes, 4 * 60)
        XCTAssertTrue(storage.installationIds.isEmpty)
    }

    func testResetTimeOfDayRoundTrip() {
        let storage = AppGroupStorage(defaults: defaults)
        storage.resetTimeOfDayMinutes = 5 * 60 + 30
        XCTAssertEqual(storage.resetTimeOfDayMinutes, 5 * 60 + 30)
    }

    func testWipeAllClearsEverything() {
        let storage = AppGroupStorage(defaults: defaults)
        storage.userLogin = "alice"
        storage.goal = Goal(commits: 2)
        storage.wipeAll()
        XCTAssertNil(storage.userLogin)
        XCTAssertEqual(storage.goal, Goal.default)
    }
}
