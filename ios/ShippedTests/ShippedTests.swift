// ShippedTests.swift
import XCTest
@testable import Shipped

/// Placeholder: proves the app target's unit tests build and run hosted in
/// the app. Feature tickets add their tests beside it.
final class ShippedTests: XCTestCase {
    func testRunsInsideTheApp() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "me.isaacmoore.shipped")
    }
}
