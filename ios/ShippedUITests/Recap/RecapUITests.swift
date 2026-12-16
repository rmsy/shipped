// RecapUITests.swift
import XCTest

/// The recap plays once a day, over the whole app on a fixture.
final class RecapUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTheGoalMetFixturePlaysItAndASecondOpenDoesNot() {
        let app = launch(fixture: "goalMet")
        let recap = app.descendants(matching: .any)["recap"]
        XCTAssertTrue(recap.waitForExistence(timeout: 15))

        // Any page can be skipped with a tap, and the whole sequence closed.
        recap.tap()
        app.buttons["recap.close"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(recap.exists)

        // A second open the same day.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(recap.waitForExistence(timeout: 3))
    }

    @MainActor
    func testItDoesNotPlayOnceSeenOnAnotherDevice() {
        let app = launch(fixture: "goalMetSeen")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.descendants(matching: .any)["recap"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testTheLastPageOffersShareAndDone() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "recap", "-fixture", "goalMetFirstDay"]
        app.launch()
        let recap = app.descendants(matching: .any)["recap"]
        XCTAssertTrue(recap.waitForExistence(timeout: 15))
        // The short sequence: the recap alone, so it is also the last page.
        recap.tap()
        XCTAssertTrue(app.buttons["recap.share"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["recap.done"].exists)
        XCTAssertFalse(app.buttons["recap.continue"].exists)
    }

    @MainActor
    private func launch(fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", fixture]
        app.launch()
        return app
    }
}
