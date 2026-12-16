// ShareUITests.swift
import XCTest

/// Share switches between its cards and hands the picked one to the system
/// share sheet.
final class ShareUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSwitchingCardsAndSharing() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "share", "-fixture", "goalMet"]
        app.launch()

        let streak = app.buttons["share.card.streak"]
        let year = app.buttons["share.card.year"]
        XCTAssertTrue(streak.waitForExistence(timeout: 15))
        XCTAssertTrue(streak.isSelected)
        XCTAssertTrue(app.buttons["share.card.day"].exists)

        year.tap()
        XCTAssertTrue(year.isSelected)
        XCTAssertFalse(streak.isSelected)

        let share = app.buttons["share.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        // The system share sheet, by either of the names iOS gives it.
        let sheet = NSPredicate { _, _ in
            app.otherElements["ActivityListView"].exists || app.navigationBars["UIActivityContentView"].exists
        }
        let shown = XCTNSPredicateExpectation(predicate: sheet, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 10), .completed)
    }

    /// Apple's accessibility audit on each card. The art is an image of a
    /// fixed size, drawn the same at every text size, so the text inside it
    /// alone may skip the Dynamic Type check; the rest of the screen must
    /// pass it all.
    @MainActor
    func testAccessibilityAudit() throws {
        // Report every card's issues, not just the first.
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "share", "-fixture", "goalMet"]
        app.launch()
        XCTAssertTrue(app.buttons["share.card.streak"].waitForExistence(timeout: 15))

        for card in ["streak", "day", "year"] {
            app.buttons["share.card.\(card)"].tap()
            let artwork = app.descendants(matching: .any)["share.artwork"].firstMatch
            XCTAssertTrue(artwork.waitForExistence(timeout: 5))
            let art = artwork.frame
            try app.performAccessibilityAudit { issue in
                guard issue.auditType == .dynamicType, let element = issue.element else { return false }
                return art.contains(element.frame)
            }
        }
    }
}
