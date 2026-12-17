// SetupTests.swift
import XCTest

/// Onboarding steps 9 to 11 with iOS's prompts and picker faked, outside
/// the flow (`-scene onboardingSetup`), which ends on what they saved.
/// The real Screen Time prompt and picker are checked on a phone (#134).
final class SetupTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Screen Time

    @MainActor
    func testAllowingScreenTimeGoesOn() {
        let app = launch()
        expect(app, at: "screenTime")
        XCTAssertFalse(app.buttons["setup.openSettings"].exists)
        passScreenTime(app)
    }

    @MainActor
    func testDecliningScreenTimeStaysAndOffersAgain() {
        let app = launch()
        expect(app, at: "screenTime")
        app.buttons["onboarding.continue"].tap()
        app.answerFakePrompt("Don’t Allow")

        // Still here, saying what to do, with Settings as the other way on.
        XCTAssertTrue(app.buttons["setup.openSettings"].waitForExistence(timeout: 5))
        expect(app, at: "screenTime")
        XCTAssertTrue(app.staticTexts["Screen Time access is off."].exists)

        // Trying again shows the prompt again.
        app.buttons["onboarding.continue"].tap()
        app.answerFakePrompt("Continue")
        expect(app, at: "chooseApps")
    }

    // MARK: Choose apps

    @MainActor
    func testPickedAppsAreSaved() {
        let app = launch()
        passScreenTime(app)
        pickApps(app)
        expect(app, at: "notifications")
        finishNotifications(app)
        XCTAssertEqual(saved(app, "screenTime"), "Screen Time allowed: true")
        XCTAssertEqual(saved(app, "picks"), "Picks: picked")
    }

    @MainActor
    func testPickingNothingTakesASecondTap() {
        let app = launch()
        passScreenTime(app)
        pickNothing(app)

        // Nothing picked: still here, saying nothing will lock.
        let lockNothing = app.buttons["setup.lockNothing"]
        XCTAssertTrue(lockNothing.waitForExistence(timeout: 5))
        expect(app, at: "chooseApps")
        XCTAssertTrue(app.staticTexts["Nothing will lock."].exists)

        lockNothing.tap()
        expect(app, at: "notifications")
        finishNotifications(app)
        XCTAssertEqual(saved(app, "picks"), "Picks: nothing")
    }

    @MainActor
    func testChoosingAppsAfterPickingNothingGoesOn() {
        let app = launch()
        passScreenTime(app)
        pickNothing(app)
        XCTAssertTrue(app.buttons["setup.lockNothing"].waitForExistence(timeout: 5))
        pickApps(app)
        expect(app, at: "notifications")
    }

    // MARK: Notifications

    @MainActor
    func testOnlyBigMomentsStartsChosenAndAsksOnce() {
        let app = launch()
        reachNotifications(app)
        XCTAssertTrue(choice(app, "bigMoments").isSelected)
        XCTAssertFalse(choice(app, "everyCommit").isSelected)
        XCTAssertFalse(choice(app, "never").isSelected)

        app.buttons["onboarding.continue"].tap()
        app.answerFakePrompt("Allow")
        expect(app, at: "saved")
        XCTAssertEqual(saved(app, "notifications"), "Notifications: bigMoments")
        XCTAssertEqual(saved(app, "notifyOnThisDevice"), "Notify on this device: true")

        // Coming back for Every commit doesn't ask again: iOS asks once.
        app.buttons["setup.harness.backToNotifications"].tap()
        expect(app, at: "notifications")
        XCTAssertTrue(choice(app, "bigMoments").isSelected)
        choice(app, "everyCommit").tap()
        XCTAssertTrue(choice(app, "everyCommit").isSelected)
        app.buttons["onboarding.continue"].tap()
        expect(app, at: "saved")
        XCTAssertEqual(app.alerts.count, 0)
        XCTAssertEqual(saved(app, "notifications"), "Notifications: everyCommit")
    }

    @MainActor
    func testDecliningThePromptSavesNever() {
        let app = launch()
        reachNotifications(app)
        choice(app, "everyCommit").tap()
        app.buttons["onboarding.continue"].tap()
        app.answerFakePrompt("Don’t Allow")
        expect(app, at: "saved")
        XCTAssertEqual(saved(app, "notifications"), "Notifications: never")
        XCTAssertEqual(saved(app, "notifyOnThisDevice"), "Notify on this device: true")
    }

    @MainActor
    func testNeverAsksNothing() {
        let app = launch()
        reachNotifications(app)
        choice(app, "never").tap()
        XCTAssertTrue(app.staticTexts["Nothing on your Lock Screen."].waitForExistence(timeout: 5))
        app.buttons["onboarding.continue"].tap()
        expect(app, at: "saved")
        XCTAssertEqual(app.alerts.count, 0)
        XCTAssertEqual(saved(app, "notifications"), "Notifications: never")
        XCTAssertEqual(saved(app, "notifyOnThisDevice"), "Notify on this device: true")
    }

    // MARK: Helpers

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "onboardingSetup", "-fixture", "notSetUp"]
        app.launch()
        return app
    }

    @MainActor
    private func passScreenTime(_ app: XCUIApplication) {
        expect(app, at: "screenTime")
        app.buttons["onboarding.continue"].tap()
        app.answerFakePrompt("Continue")
        expect(app, at: "chooseApps")
    }

    @MainActor
    private func pickApps(_ app: XCUIApplication) {
        app.buttons["onboarding.continue"].tap()
        app.passSetupStep("chooseApps", firstTime: true)
    }

    @MainActor
    private func pickNothing(_ app: XCUIApplication) {
        app.buttons["onboarding.continue"].tap()
        tapWhenThere(app.buttons["setup.fakePicker.done"])
    }

    @MainActor
    private func reachNotifications(_ app: XCUIApplication) {
        passScreenTime(app)
        pickApps(app)
        expect(app, at: "notifications")
    }

    /// Never, which asks nothing, to reach what was saved.
    @MainActor
    private func finishNotifications(_ app: XCUIApplication) {
        choice(app, "never").tap()
        app.buttons["onboarding.continue"].tap()
        expect(app, at: "saved")
    }

    @MainActor
    private func choice(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons["setup.notifications.\(name)"]
    }

    @MainActor
    private func tapWhenThere(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), file: file, line: line)
        element.tap()
    }

    @MainActor
    private func expect(_ app: XCUIApplication, at step: String, file: StaticString = #filePath,
                        line: UInt = #line) {
        XCTAssertTrue(app.descendants(matching: .any)["setup.harness.\(step)"].waitForExistence(timeout: 10),
                      "Expected \(step)", file: file, line: line)
    }

    @MainActor
    private func saved(_ app: XCUIApplication, _ name: String) -> String {
        app.staticTexts["setup.saved.\(name)"].label
    }
}

extension XCUIApplication {
    /// For a walk through the flow that taps Continue on every step: after
    /// Continue on steps 9 to 11, allows the fake Screen Time prompt, picks
    /// apps in the fake picker, or allows the fake notification prompt,
    /// which shows only the first time. Anywhere else does nothing.
    @MainActor
    func passSetupStep(_ step: String, firstTime: Bool, file: StaticString = #filePath, line: UInt = #line) {
        switch step {
        case "screenTime":
            answerFakePrompt("Continue", file: file, line: line)
        case "chooseApps":
            let pick = buttons["setup.fakePicker.pick"]
            XCTAssertTrue(pick.waitForExistence(timeout: 5), file: file, line: line)
            pick.tap()
        case "notifications" where firstTime:
            answerFakePrompt("Allow", file: file, line: line)
        default:
            break
        }
    }

    /// Taps a button of the fake system prompt.
    @MainActor
    func answerFakePrompt(_ button: String, file: StaticString = #filePath, line: UInt = #line) {
        let alert = alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Expected a prompt", file: file, line: line)
        alert.buttons[button].tap()
    }
}
