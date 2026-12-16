// LaunchTests.swift
import XCTest

/// Placeholder: proves the UI tests build and can launch the app. The flow
/// tests come with #128.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
    }
}
