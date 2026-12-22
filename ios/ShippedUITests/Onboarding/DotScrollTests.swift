// DotScrollTests.swift
import XCTest

/// At the largest text size the onboarding pages with dots run past the
/// screen, and a swipe that starts on the dots scrolls them (#432).
final class DotScrollTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testASwipeOnThePracticeLockScrollsToTheButton() {
        let app = launch(scene: "practiceLocked", fixture: "notSetUp")
        // The lock is hidden from accessibility, so it has no frame to ask
        // for: it is halfway between the heading and the count.
        let lock = (app.only("practice.heading").frame.maxY + app.only("practice.count").frame.minY) / 2
        swipeUp(app, from: lock, moving: app.only("practice.count"))
    }

    @MainActor
    func testASwipeOnTheTrialRemindersBellScrollsToTheButtons() {
        let app = launch(scene: "trialReminder", fixture: "notSetUp")
        let bell = app.images["Bell"]
        XCTAssertTrue(bell.waitForExistence(timeout: 15))
        swipeUp(app, from: bell.frame.midY, moving: app.only("paywall.reminder.allow", .button))
    }

    @MainActor
    func testASwipeOnGoShipsFlameScrollsToTheCount() {
        let app = launch(scene: "goShip", fixture: "firstDay")
        swipeUp(app, from: app.only("goShip.flame").frame.midY, moving: app.only("goShip.line"))
    }

    // MARK: Helpers

    @MainActor
    private func launch(scene: String, fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-scene", scene, "-fixture", fixture,
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        return app
    }

    /// Drags up from `y`, in the middle of the screen's width, and expects
    /// `element`, under the dots, to move up with the page.
    @MainActor
    private func swipeUp(_ app: XCUIApplication, from y: CGFloat, moving element: XCUIElement,
                         file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        XCTAssertTrue((window.minY..<window.maxY).contains(y), "The dots are off screen, at \(y)", file: file, line: line)
        let before = element.frame.minY

        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.midX, dy: y))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -200)))

        XCTAssertLessThan(element.frame.minY, before - 50, "The page didn't scroll", file: file, line: line)
    }
}
