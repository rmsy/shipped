// SettingsUITests.swift
import XCTest

/// Settings opens each of its pages, saves what they change, warns before a
/// change that locks apps again, and keeps at least one day counting.
final class SettingsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ scene: String, fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", scene, "-fixture", fixture]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// Each of Settings' own pages opens from its row, and going back
    /// leaves the setting as it was.
    @MainActor
    func testEachPageOpensFromItsRow() {
        let app = launch("settings", fixture: "threeOfFive")
        for page in ["goal", "days", "dayEnd", "lockedApps"] {
            let row = app.buttons["settings.row.\(page)"]
            XCTAssertTrue(row.waitForExistence(timeout: 15), page)
            row.tap()
            XCTAssertTrue(element(app, "settings.page.\(page)").waitForExistence(timeout: 5), page)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5), page)
        }
        // The rows that open other screens are there too.
        for row in ["accounts", "whatCounts", "notifications", "emergencyPass", "subscription", "help"] {
            XCTAssertTrue(app.buttons["settings.row.\(row)"].exists, row)
        }
    }

    /// With today's goal of 5 met, raising it to 6 says it locks apps
    /// again before saving, and saving changes the row.
    @MainActor
    func testRaisingTheGoalPastTodaysCountWarnsThenSaves() {
        let app = launch("settings", fixture: "goalMet")
        let row = app.buttons["settings.row.goal"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        XCTAssertTrue(row.label.contains("5"), row.label)
        row.tap()

        let warning = element(app, "settings.locksAgain")
        let more = app.buttons["settings.goal.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertFalse(warning.exists, "Nothing changed yet")
        more.tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        app.buttons["settings.goal.fewer"].tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5), "Back to 5: still met")
        more.tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 5))

        app.buttons["settings.done"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("6"), row.label)
    }

    /// Turning every day off but one leaves that one on.
    @MainActor
    func testTheLastDayCannotBeTurnedOff() {
        let app = launch("settingsDays", fixture: "threeOfFive")
        let friday = app.buttons["settings.day.friday"]
        XCTAssertTrue(friday.waitForExistence(timeout: 15))
        for day in ["monday", "tuesday", "wednesday", "thursday"] {
            let button = app.buttons["settings.day.\(day)"]
            XCTAssertTrue(button.isSelected, day)
            button.tap()
            XCTAssertFalse(button.isSelected, day)
        }
        XCTAssertTrue(friday.isSelected)
        XCTAssertFalse(friday.isEnabled, "The last day on can't be turned off")
        friday.tap()
        XCTAssertTrue(friday.isSelected)

        // Another day on frees Friday again.
        app.buttons["settings.day.saturday"].tap()
        XCTAssertTrue(friday.isEnabled)
    }

    /// Dragging the wheel up moves the day end later, and Done saves it.
    @MainActor
    func testTheDayEndWheelMovesLaterAndSaves() {
        let app = launch("settings", fixture: "threeOfFive")
        let row = app.buttons["settings.row.dayEnd"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let before = row.label
        row.tap()
        let wheel = element(app, "settings.dayEnd.value")
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        let start = wheel.value as? String
        wheel.swipeUp()
        XCTAssertNotEqual(wheel.value as? String, start)
        app.buttons["settings.done"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertNotEqual(row.label, before)
    }

    /// The quiet note when iCloud is off, with its button to iOS Settings.
    @MainActor
    func testTheICloudOffNoteShows() {
        let app = launch("settingsICloudOff", fixture: "threeOfFive")
        XCTAssertTrue(element(app, "settings.iCloud").waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["settings.iCloud.open"].exists)
    }

    /// After the user deleted Shipped's data from iCloud, the note offers
    /// to sync again in place of opening iOS Settings, and goes once it
    /// does.
    @MainActor
    func testTheICloudPausedNoteOffersToSyncAgain() {
        let app = launch("settingsICloudPaused", fixture: "threeOfFive")
        XCTAssertTrue(element(app, "settings.iCloud").waitForExistence(timeout: 15))
        let resume = app.buttons["settings.iCloud.resume"]
        XCTAssertTrue(resume.exists)
        XCTAssertFalse(app.buttons["settings.iCloud.open"].exists)
        resume.tap()
        XCTAssertTrue(element(app, "settings.iCloud").waitForNonExistence(timeout: 5))
    }

    /// After the user switched iCloud accounts, the note asks before adding
    /// this device's data to the new one: "Not now" changes nothing, "Add
    /// history" syncs and the note goes.
    @MainActor
    func testTheSwitchedICloudAccountNoteAsksBeforeMerging() {
        let app = launch("settingsICloudSwitched", fixture: "threeOfFive")
        XCTAssertTrue(element(app, "settings.iCloud").waitForExistence(timeout: 15))
        let merge = app.buttons["settings.iCloud.merge"]
        XCTAssertTrue(merge.exists)
        XCTAssertFalse(app.buttons["settings.iCloud.open"].exists)

        let question = app.alerts.firstMatch
        merge.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.buttons["Not now"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))
        XCTAssertTrue(merge.exists)

        merge.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.buttons["Add history"].tap()
        XCTAssertTrue(element(app, "settings.iCloud").waitForNonExistence(timeout: 5))
    }
}
