// SecondDeviceUITests.swift
import XCTest

/// A device that finds the user's data in iCloud (#106): welcome back, the
/// two steps with iOS's prompt and picker faked, finish setup, start fresh,
/// a different iCloud account, and the wait for iCloud's first answer.
final class SecondDeviceUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Welcome back and finish setup

    @MainActor
    func testWelcomeBackThenTwoStepsOpenTheTabs() {
        let app = launch(["-fixture", "secondDevice"])
        XCTAssertTrue(element(app, "root.secondDevice").waitForExistence(timeout: 15))
        expectPage(app, "welcome")
        XCTAssertFalse(element(app, "root.onboarding").exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)

        tap(app.buttons["secondDevice.continue"])
        passScreenTime(app)
        pickApps(app)

        // Set up: the tabs, and no notification prompt on the way.
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.alerts.count, 0)
        XCTAssertFalse(element(app, "root.secondDevice").exists)
    }

    @MainActor
    func testBackFromAStepShowsWhatIsLeft() {
        let app = launch(["-fixture", "secondDevice"])
        expectPage(app, "welcome")
        tap(app.buttons["secondDevice.continue"])
        passScreenTime(app)

        tap(app.buttons["secondDevice.back"])
        expectPage(app, "finishSetup")
        XCTAssertEqual(row(app, "screenTime").value as? String, "Done")
        XCTAssertEqual(row(app, "chooseApps").value as? String, "Not done")
        XCTAssertTrue(element(app, "secondDevice.nothingLocked").exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)

        // The button goes on with what is left.
        XCTAssertEqual(app.buttons["secondDevice.continue"].label, "Pick apps")
        tap(app.buttons["secondDevice.continue"])
        XCTAssertTrue(step(app, "chooseApps").waitForExistence(timeout: 5))
    }

    @MainActor
    func testFinishSetupAfterWelcome() {
        let app = launch(["-scene", "secondDeviceFinish", "-fixture", "secondDevice"])
        expectPage(app, "finishSetup")
        XCTAssertEqual(row(app, "screenTime").value as? String, "Not done")
        XCTAssertEqual(row(app, "chooseApps").value as? String, "Not done")
        XCTAssertEqual(app.buttons["secondDevice.continue"].label, "Allow Screen Time")
        tap(app.buttons["secondDevice.continue"])
        XCTAssertTrue(step(app, "screenTime").waitForExistence(timeout: 5))
    }

    // MARK: Start fresh

    @MainActor
    func testStartFreshAsksThenRunsOnboardingFromTheGoal() {
        let app = launch(["-fixture", "secondDevice"])
        expectPage(app, "welcome")
        tap(app.buttons["secondDevice.startFresh"])
        tap(confirmStartFresh(app))

        XCTAssertTrue(element(app, "onboarding.step.dailyGoal").waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "onboarding.step.distractions").exists)
        XCTAssertFalse(element(app, "onboarding.step.connectGitHub").exists)
    }

    @MainActor
    func testCancellingStartFreshStaysOnWelcome() {
        let app = launch(["-fixture", "secondDevice"])
        expectPage(app, "welcome")
        tap(app.buttons["secondDevice.startFresh"])
        XCTAssertTrue(confirmStartFresh(app).waitForExistence(timeout: 5))
        dismissConfirmation(app)
        expectPage(app, "welcome")
        XCTAssertFalse(confirmStartFresh(app).exists)
        XCTAssertFalse(element(app, "root.onboarding").exists)
    }

    // MARK: A different iCloud account

    @MainActor
    func testADifferentICloudAccountAsksBeforeMerging() {
        let app = launch(["-scene", "secondDeviceOtherICloud", "-fixture", "secondDevice"])
        expectPage(app, "otherICloudAccount")
        tap(app.buttons["secondDevice.iCloud.merge"])
        expectPage(app, "welcome")
    }

    @MainActor
    func testNotNowGoesOnWithoutMerging() {
        let app = launch(["-scene", "secondDeviceOtherICloud", "-fixture", "secondDevice"])
        expectPage(app, "otherICloudAccount")
        tap(app.buttons["secondDevice.iCloud.notNow"])
        expectPage(app, "welcome")
    }

    // MARK: Waiting for iCloud

    @MainActor
    func testASlowFirstICloudAnswerDoesNotShowOnboarding() {
        // iCloud answers after 3 seconds with the user's data. Onboarding's
        // first step stands for onboarding: the scene's own marker takes
        // the place of the root's. Checked from launch until welcome back.
        let app = launch(["-scene", "iCloudWait", "-fixture", "notSetUp"])
        let welcome = element(app, "secondDevice.welcome.headline")
        let onboarding = element(app, "onboarding.step.distractions")
        let deadline = Date().addingTimeInterval(20)
        while !welcome.exists, Date() < deadline {
            XCTAssertFalse(onboarding.exists, "Onboarding showed before iCloud answered.")
            _ = welcome.waitForExistence(timeout: 0.25)
        }
        XCTAssertTrue(welcome.exists)
        XCTAssertFalse(onboarding.exists)
    }

    @MainActor
    func testNothingFromICloudShowsOnboardingAfterTheWait() {
        let app = launch(["-scene", "iCloudWaitNothing", "-fixture", "notSetUp"])
        XCTAssertTrue(element(app, "secondDevice.iCloudWait").waitForExistence(timeout: 15))
        XCTAssertFalse(element(app, "onboarding.step.distractions").exists)
        XCTAssertTrue(element(app, "onboarding.step.distractions").waitForExistence(timeout: 15))
        XCTAssertFalse(element(app, "secondDevice.iCloudWait").exists)
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// A step's page: its buttons are found inside it, so a page on its
    /// way out can't take the tap.
    private func step(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        element(app, "secondDevice.step.\(name)")
    }

    private func row(_ app: XCUIApplication, _ step: String) -> XCUIElement {
        element(app, "secondDevice.row.\(step)")
    }

    @MainActor
    private func expectPage(_ app: XCUIApplication, _ page: String, file: StaticString = #filePath,
                            line: UInt = #line) {
        XCTAssertTrue(element(app, "secondDevice.\(page).headline").waitForExistence(timeout: 15),
                      "Expected \(page)", file: file, line: line)
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "Expected \(element)", file: file, line: line)
        element.tap()
    }

    /// The confirmation's Start fresh. iOS shows the dialog as a popover,
    /// where the button can appear twice, one inside the other.
    private func confirmStartFresh(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["secondDevice.startFresh.confirm"].firstMatch
    }

    /// Closes the confirmation without starting fresh: its Cancel where
    /// iOS shows one, else a tap outside the popover.
    @MainActor
    private func dismissConfirmation(_ app: XCUIApplication) {
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists {
            cancel.tap()
        } else {
            let outside = app.descendants(matching: .any)["dismiss popup"].firstMatch
            if outside.exists {
                outside.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
            }
        }
    }

    /// The Screen Time step, allowing the fake prompt.
    @MainActor
    private func passScreenTime(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(step(app, "screenTime").buttons["onboarding.continue"], file: file, line: line)
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Expected the Screen Time prompt", file: file, line: line)
        alert.buttons["Continue"].tap()
        XCTAssertTrue(step(app, "chooseApps").waitForExistence(timeout: 5), file: file, line: line)
    }

    /// The Choose apps step, picking apps in the fake picker.
    @MainActor
    private func pickApps(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(step(app, "chooseApps").buttons["onboarding.continue"], file: file, line: line)
        tap(app.buttons["setup.fakePicker.pick"], file: file, line: line)
    }
}
