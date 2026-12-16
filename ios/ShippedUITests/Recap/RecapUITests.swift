// RecapUITests.swift
import XCTest

/// The recap plays once a day, over the whole app on a fixture, and again
/// whenever Today's met count is tapped. In the scene launcher its close
/// button marks it: the launcher wraps a scene in an identifier of its
/// own, which hides the recap's container identifier.
final class RecapUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTheGoalMetFixturePlaysItAndASecondOpenDoesNot() {
        let app = launch(fixture: "goalMet")
        let close = app.buttons["recap.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))

        // Any page can be skipped with a tap, and the whole sequence closed.
        tapMiddle(of: app)
        close.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(close.exists)

        // A second open the same day.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(close.waitForExistence(timeout: 3))
    }

    @MainActor
    func testItDoesNotPlayOnceSeenOnAnotherDevice() {
        let app = launch(fixture: "goalMetSeen")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["recap.close"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testTodaysMetCountReplaysItEveryTime() {
        let app = launch(fixture: "goalMetSeen")
        let count = app.buttons["today.count"]
        let recap = app.otherElements["recap"]
        let close = app.buttons["recap.close"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        XCTAssertFalse(recap.waitForExistence(timeout: 3))

        for _ in 1...2 {
            count.tap()
            XCTAssertTrue(recap.waitForExistence(timeout: 5))
            close.tap()
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            XCTAssertFalse(recap.exists)
        }
    }

    @MainActor
    func testTheLastPageOffersShareAndDone() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "recap", "-fixture", "goalMetFirstDay"]
        app.launch()
        XCTAssertTrue(app.buttons["recap.close"].waitForExistence(timeout: 15))
        // The short sequence: the recap alone, so it is also the last page.
        tapMiddle(of: app)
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

    /// A tap in the middle of the screen, away from the buttons.
    @MainActor
    private func tapMiddle(of app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
    }
}
