// NotificationSettingsUITests.swift
import XCTest

/// Notifications in Settings, with iOS's permission faked by the scene: each
/// style saves; a notifying style asks first, and declining keeps it; with
/// notifications off in iOS the choices stay and a note says this device
/// won't get them; the switch.
final class NotificationSettingsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// `notifications` starts allowed, `notificationsNotAsked` with Apple's
    /// prompt still to show (a demo one), `notificationsOff` turned off in
    /// iOS. Each is on a fixture on Only big moments with the switch on.
    @MainActor
    private func launch(_ scene: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", scene, "-fixture", "threeOfFive"]
        app.launch()
        return app
    }

    /// The style row, a menu.
    @MainActor
    private func style(_ app: XCUIApplication) -> XCUIElement {
        let row = app.descendants(matching: .any)["notifications.style"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        return row
    }

    @MainActor
    private func pick(_ name: String, in app: XCUIApplication) {
        style(app).tap()
        let item = app.buttons[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), name)
        item.tap()
    }

    /// Taps one of the demo prompt's buttons, once it shows.
    @MainActor
    private func answerPrompt(_ button: String, in app: XCUIApplication) {
        let prompt = app.alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons[button].tap()
    }

    @MainActor
    private func offNote(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["notifications.offInIOS"]
    }

    @MainActor
    private func wait(for element: XCUIElement, _ format: String, _ argument: String) {
        let found = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, argument), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [found], timeout: 5), .completed,
                       "\(element.label) \(String(describing: element.value)): not \(format) \(argument)")
    }

    /// Waits for the note to go, after a change that means this device
    /// wouldn't notify anyway.
    @MainActor
    private func waitForNoNote(_ app: XCUIApplication) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: offNote(app))
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "The note stayed")
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, containing text: String) {
        wait(for: element, "label CONTAINS %@", text)
    }

    @MainActor
    private func thisDevice(_ app: XCUIApplication) -> XCUIElement {
        app.switches["notifications.thisDevice"]
    }

    /// Taps the switch itself, at the row's trailing end.
    @MainActor
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    @MainActor
    private func waitForValue(_ toggle: XCUIElement, _ value: String) {
        wait(for: toggle, "value == %@", value)
    }

    @MainActor
    func testEachStyleSaves() {
        let app = launch("notifications")
        waitForLabel(style(app), containing: "Only big moments")
        pick("Every commit", in: app)
        waitForLabel(style(app), containing: "Every commit")
        pick("Never", in: app)
        waitForLabel(style(app), containing: "Never")
        pick("Only big moments", in: app)
        waitForLabel(style(app), containing: "Only big moments")
        XCTAssertFalse(app.alerts.firstMatch.exists, "Allowed already: nothing to ask")
    }

    @MainActor
    func testANotifyingStyleAsksFirstAndDecliningKeepsIt() {
        let app = launch("notificationsNotAsked")
        pick("Never", in: app)
        waitForLabel(style(app), containing: "Never")
        XCTAssertFalse(app.alerts.firstMatch.exists, "Never asks nothing")

        pick("Every commit", in: app)
        answerPrompt("Don’t Allow", in: app)
        // Kept for the user's other devices; this one says it won't notify.
        waitForLabel(style(app), containing: "Every commit")
        XCTAssertTrue(offNote(app).waitForExistence(timeout: 5))
        XCTAssertTrue(thisDevice(app).exists)

        pick("Never", in: app)
        waitForNoNote(app)
    }

    @MainActor
    func testAllowingThePromptSavesTheStyle() {
        let app = launch("notificationsNotAsked")
        pick("Never", in: app)
        pick("Every commit", in: app)
        answerPrompt("Allow", in: app)
        waitForLabel(style(app), containing: "Every commit")
        XCTAssertTrue(thisDevice(app).exists)
        XCTAssertFalse(offNote(app).exists)
    }

    @MainActor
    func testOffInIOSKeepsTheChoicesAndShowsTheNote() {
        let app = launch("notificationsOff")
        XCTAssertTrue(offNote(app).waitForExistence(timeout: 15))
        waitForLabel(style(app), containing: "Only big moments")
        XCTAssertTrue(app.buttons["notifications.openSettings"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists, "No nagging")

        let toggle = thisDevice(app)
        waitForValue(toggle, "1")
        flip(toggle)
        waitForValue(toggle, "0")
        waitForNoNote(app)
        flip(toggle)
        waitForValue(toggle, "1")
        XCTAssertTrue(offNote(app).waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists, "iOS can't ask again")
    }

    @MainActor
    func testTheSwitchTurnsOffAndOn() {
        let app = launch("notifications")
        let toggle = thisDevice(app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        waitForValue(toggle, "1")
        flip(toggle)
        waitForValue(toggle, "0")
        flip(toggle)
        waitForValue(toggle, "1")
    }

    @MainActor
    func testDecliningFromTheSwitchStillTurnsItOn() {
        let app = launch("notificationsNotAsked")
        let toggle = thisDevice(app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        flip(toggle)
        waitForValue(toggle, "0")
        XCTAssertFalse(app.alerts.firstMatch.exists, "Turning it off asks nothing")

        flip(toggle)
        answerPrompt("Don’t Allow", in: app)
        // The switch and the style stay as set; the note says this device
        // won't get notifications.
        waitForValue(toggle, "1")
        XCTAssertTrue(offNote(app).waitForExistence(timeout: 5))
        waitForLabel(style(app), containing: "Only big moments")
    }
}
