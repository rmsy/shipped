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

    /// At every kind of text size, every tab of the picker is on screen when
    /// Share opens, clear of the buttons pinned below, and a tap on one picks
    /// its card. Below the accessibility sizes the picker sits above
    /// the art only where the two don't fit above the buttons.
    @MainActor
    func testThePickerIsOnScreenWhenShareOpens() {
        let sizes = [
            (name: Self.defaultTextSize, isAccessibility: false),
            (name: "UICTContentSizeCategoryXXXL", isAccessibility: false),
            (name: "UICTContentSizeCategoryAccessibilityM", isAccessibility: true),
            (name: Self.largestTextSize, isAccessibility: true),
        ]
        for (textSize, isAccessibility) in sizes {
            let app = launch(textSize: textSize)
            let share = app.buttons["share.share"]
            XCTAssertTrue(share.waitForExistence(timeout: 15), textSize)
            let artwork = app.descendants(matching: .any)["share.artwork"].firstMatch
            XCTAssertTrue(artwork.waitForExistence(timeout: 5), textSize)
            let window = app.windows.firstMatch.frame
            // The buttons' background starts above Share, by their padding.
            let buttonsTop = share.frame.minY - 14

            for card in Self.cards {
                let tab = app.buttons["share.card.\(card)"]
                XCTAssertTrue(tab.exists, "\(card) at \(textSize)")
                XCTAssertGreaterThanOrEqual(tab.frame.minY, window.minY, "\(card) at \(textSize)")
                XCTAssertLessThanOrEqual(tab.frame.maxY, buttonsTop, "\(card) at \(textSize)")
            }

            let year = app.buttons["share.card.year"]
            let pickerIsFirst = year.frame.minY < artwork.frame.minY
            if isAccessibility {
                XCTAssertTrue(pickerIsFirst, textSize)
            } else if pickerIsFirst {
                XCTAssertGreaterThan(artwork.frame.maxY, buttonsTop, "Both fit at \(textSize)")
            }

            year.tap()
            XCTAssertTrue(year.isSelected, textSize)
        }
    }

    /// Apple's accessibility audit on each card, at the default and the
    /// largest text size. The art is an image of a fixed size, drawn the
    /// same at every text size, so the text inside it alone may skip the
    /// Dynamic Type check; the rest of the screen must pass it all.
    @MainActor
    func testAccessibilityAudit() throws {
        // Report every card's issues, not just the first.
        continueAfterFailure = true
        for textSize in [Self.defaultTextSize, Self.largestTextSize] {
            let app = launch(textSize: textSize)
            XCTAssertTrue(app.buttons["share.card.streak"].waitForExistence(timeout: 15), textSize)

            for card in Self.cards {
                app.buttons["share.card.\(card)"].tap()
                let artwork = app.descendants(matching: .any)["share.artwork"].firstMatch
                XCTAssertTrue(artwork.waitForExistence(timeout: 5), "\(card) at \(textSize)")
                let art = artwork.frame
                try app.performAccessibilityAudit { issue in
                    guard issue.auditType == .dynamicType, let element = issue.element else { return false }
                    return art.contains(element.frame)
                }
            }
        }
    }

    private static let cards = ["streak", "day", "year"]
    private static let defaultTextSize = "UICTContentSizeCategoryL"
    private static let largestTextSize = "UICTContentSizeCategoryAccessibilityXXXL"

    @MainActor
    private func launch(textSize: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-scene", "share", "-fixture", "goalMet",
            "-UIPreferredContentSizeCategoryName", textSize,
        ]
        app.launch()
        return app
    }
}
