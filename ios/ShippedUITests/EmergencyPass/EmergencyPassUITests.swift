// EmergencyPassUITests.swift
import XCTest

/// The emergency pass alone in the scene launcher, on fixtures. Apps really
/// opening and locking again needs a device (#134).
final class EmergencyPassUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testHoldingToTheEndStartsThePass() {
        let app = launch(fixture: "threeOfFive")
        let ring = app.descendants(matching: .any)["pass.hold"]
        XCTAssertTrue(ring.waitForExistence(timeout: 15))
        ring.press(forDuration: 2.2)
        XCTAssertTrue(app.descendants(matching: .any)["pass.running"].waitForExistence(timeout: 5))
        XCTAssertFalse(ring.exists)
    }

    @MainActor
    func testLettingGoEarlyKeepsThePass() {
        let app = launch(fixture: "threeOfFive")
        let ring = app.descendants(matching: .any)["pass.hold"]
        XCTAssertTrue(ring.waitForExistence(timeout: 15))
        ring.press(forDuration: 0.5)
        XCTAssertFalse(app.descendants(matching: .any)["pass.running"].waitForExistence(timeout: 3))
        XCTAssertTrue(ring.exists)
    }

    @MainActor
    func testARunningPassShowsTheTimeLeft() {
        let app = launch(fixture: "passRunning")
        XCTAssertTrue(app.descendants(matching: .any)["pass.running"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.descendants(matching: .any)["pass.hold"].exists)
    }

    @MainActor
    func testAUsedPassShowsWhenAndTheNextOne() {
        let app = launch(fixture: "passUsed")
        XCTAssertTrue(app.descendants(matching: .any)["pass.used"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.descendants(matching: .any)["pass.hold"].exists)
        XCTAssertTrue(app.staticTexts["Your next pass is Monday."].exists)
    }

    @MainActor
    func testTheRingStaysPutInEveryState() {
        assertRingStaysPut(textSize: "UICTContentSizeCategoryL")
    }

    /// The largest size below the accessibility ones, where the heading
    /// needs more than its share of the page.
    @MainActor
    func testTheRingStaysPutWithATallHeading() {
        assertRingStaysPut(textSize: "UICTContentSizeCategoryXXXL")
    }

    @MainActor
    private func assertRingStaysPut(textSize: String) {
        let app = launch(fixture: "threeOfFive", textSize: textSize)
        let available = app.descendants(matching: .any)["pass.hold"]
        XCTAssertTrue(available.waitForExistence(timeout: 15))
        let middle = available.frame.midY

        available.press(forDuration: 2.2)
        let running = app.descendants(matching: .any)["pass.running"]
        XCTAssertTrue(running.waitForExistence(timeout: 5))
        XCTAssertEqual(running.frame.midY, middle, accuracy: 1, "running")

        let used = launch(fixture: "passUsed", textSize: textSize).descendants(matching: .any)["pass.used"]
        XCTAssertTrue(used.waitForExistence(timeout: 15))
        XCTAssertEqual(used.frame.midY, middle, accuracy: 1, "used")
    }

    @MainActor
    func testAtTheLargestTextSizeThePageScrollsToItsEnd() {
        let app = launch(fixture: "threeOfFive", textSize: "UICTContentSizeCategoryAccessibilityXXXL")
        let last = app.staticTexts["1 pass left this week"]
        XCTAssertTrue(last.waitForExistence(timeout: 15))
        for _ in 0..<5 where !last.isHittable { app.swipeUp() }
        XCTAssertTrue(last.isHittable)
        XCTAssertLessThanOrEqual(last.frame.maxY, app.frame.maxY)
    }

    @MainActor
    private func launch(fixture: String, textSize: String = "UICTContentSizeCategoryL") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "emergencyPass", "-fixture", fixture, "-AppleLanguages", "(en)",
                               "-AppleLocale", "en_US", "-UIPreferredContentSizeCategoryName", textSize]
        app.launch()
        return app
    }
}
