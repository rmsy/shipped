// UnitTestHostTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The app stays idle while it hosts these tests.
@MainActor
final class UnitTestHostTests: XCTestCase {
    func testTellsAUnitTestRunFromAnyOtherLaunch() {
        XCTAssertTrue(UnitTestHost.runs(in: ["XCTestConfigurationFilePath": "/tmp/x.xctestconfiguration"]))
        XCTAssertFalse(UnitTestHost.runs(in: [:]))
        XCTAssertTrue(UnitTestHost.isRunning)
    }

    /// `AppDelegate` sets these at every launch of the real app.
    func testTheRealAppDidNotLaunch() {
        XCTAssertNil(Ingest.client)
        XCTAssertNil(Subscriptions.shared.backend)
    }
}
