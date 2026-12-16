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

    func testUserLoginRoundTrip() {
        let storage = AppGroupStorage(defaults: defaults)
        XCTAssertNil(storage.userLogin)
        storage.userLogin = "alice"
        XCTAssertEqual(storage.userLogin, "alice")
    }

    func testMissingValuesYieldDefaults() {
        let storage = AppGroupStorage(defaults: defaults)
        XCTAssertNil(storage.userLogin)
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
        storage.resetTimeOfDayMinutes = 6 * 60
        storage.wipeAll()
        XCTAssertNil(storage.userLogin)
        XCTAssertEqual(storage.resetTimeOfDayMinutes, 4 * 60)
    }
}
