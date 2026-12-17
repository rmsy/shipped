// HelpUITests.swift
import XCTest

/// Help and feedback: its rows, and the page that shows the address and
/// details to copy when the phone has no mail account. Help's scenes say
/// there is none, so these run the same on every simulator.
final class HelpUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ scene: String, fixture: String = "threeOfFive") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", scene, "-fixture", fixture]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// In English: feedback and the support page, no translation row.
    /// Without mail, "Send feedback" shows the address and the details, and
    /// each copies.
    @MainActor
    func testSendFeedbackWithoutMailShowsWhatToCopy() {
        let app = launch("help")
        let feedback = app.buttons["help.row.feedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 15))
        XCTAssertTrue(element(app, "help.row.support").exists)
        XCTAssertFalse(element(app, "help.row.translation").exists, "English needs no translation row")

        feedback.tap()
        XCTAssertTrue(element(app, "help.copy").waitForExistence(timeout: 5))
        let to = element(app, "help.copy.to").label
        XCTAssertTrue(to.contains("support@example.com"), to)
        let details = element(app, "help.copy.details.text").label
        XCTAssertTrue(details.contains("Goal: 5"), details)
        XCTAssertTrue(details.contains("Screen Time: allowed"), details)
        XCTAssertFalse(details.contains("mona"), "No account names: \(details)")

        let address = app.buttons["help.copy.address"]
        address.tap()
        XCTAssertTrue(address.label.contains("copied"), address.label)
        let copyDetails = app.buttons["help.copy.details"]
        copyDetails.tap()
        XCTAssertTrue(copyDetails.label.contains("copied"), copyDetails.label)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
    }

    /// Outside English the translation row shows, and its message says
    /// which locale it is about.
    @MainActor
    func testTranslationRowOutsideEnglish() {
        let app = launch("helpTranslation")
        let translation = element(app, "help.row.translation")
        XCTAssertTrue(translation.waitForExistence(timeout: 15))
        translation.tap()
        XCTAssertTrue(element(app, "help.copy").waitForExistence(timeout: 5))
        let details = element(app, "help.copy.details.text").label
        XCTAssertTrue(details.hasPrefix("Shipped translation ("), details)
    }

    /// Settings' Help and feedback row opens this screen.
    @MainActor
    func testSettingsOpensHelp() {
        let app = launch("settings")
        let row = app.buttons["settings.row.help"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()
        XCTAssertTrue(element(app, "help").waitForExistence(timeout: 5))
    }
}
