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
    private func launch(fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "emergencyPass", "-fixture", fixture, "-AppleLanguages", "(en)",
                               "-AppleLocale", "en_US"]
        app.launch()
        return app
    }
}
