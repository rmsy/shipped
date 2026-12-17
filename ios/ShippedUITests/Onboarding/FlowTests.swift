// FlowTests.swift
import XCTest

/// The onboarding flow, with placeholders for the steps not built yet and
/// the paywall, which a fixture sells at once: forward and back, resuming
/// after quitting, and Go ship's flame.
final class FlowTests: XCTestCase {
    private let steps = [
        "distractions", "practiceLocked", "practiceUnlocked", "practiceDayTwo",
        "connectGitHub", "dailyGoal", "promise", "countingDays",
        "screenTime", "chooseApps", "notifications", "paywall", "goShip",
    ]

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTheWholeFlowForwardAndBack() {
        let app = launch()
        let back = app.buttons["onboarding.back"]

        expect(app, at: "distractions")
        XCTAssertFalse(back.exists)
        XCTAssertEqual(progress(app), "Step 1 of 13")

        // Forward through every step, and back one from each. Once Screen
        // Time is allowed, Back skips its step.
        for (index, step) in steps.enumerated().dropLast() {
            expect(app, at: step)
            if index > 0 {
                back.tap()
                let previous = step == "chooseApps" ? "countingDays" : steps[index - 1]
                expect(app, at: previous)
                pass(app, previous)
                expect(app, at: step)
            }
            if step == "paywall" { subscribe(app) } else { pass(app, step) }
        }
        expect(app, at: "goShip")
        XCTAssertEqual(progress(app), "Step 13 of 13")
        XCTAssertFalse(app.buttons["onboarding.continue"].exists)

        // The paywall is done by now: Go ship has no Back.
        XCTAssertFalse(back.exists)

        // A tab leaves the flow for the app's own tabs.
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5))
        XCTAssertEqual(tabBar.buttons.count, 3)
        tabBar.buttons.element(boundBy: 1).tap()
        let flow = app.descendants(matching: .any)["root.onboarding"]
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: flow)
        waitForExpectations(timeout: 5)
        // The placeholder steps link no GitHub account, so its problem
        // screen shows in place of the tabs.
        XCTAssertTrue(app.descendants(matching: .any)["root.problem"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testQuittingResumesAtTheFirstUnfinishedStep() {
        var app = launch()
        expect(app, at: "distractions")
        for _ in 0..<4 { next(app) }
        expect(app, at: "connectGitHub")

        app = relaunch(app)
        expect(app, at: "connectGitHub")
        for _ in 0..<4 { next(app) }
        expect(app, at: "screenTime")

        app = relaunch(app)
        expect(app, at: "screenTime")
        for step in ["screenTime", "chooseApps", "notifications"] { pass(app, step) }
        expect(app, at: "paywall")

        app = relaunch(app)
        expect(app, at: "paywall")
        // Back after resuming still goes to the step before.
        app.buttons["onboarding.back"].tap()
        expect(app, at: "notifications")
    }

    /// Go ship before any commit, and once commits have counted. A lone
    /// scene doesn't follow store changes (only the app's root does), so
    /// each state is its own fixture.
    @MainActor
    func testAFixtureCommitLightsTheFlame() {
        var app = XCUIApplication()
        app.launchArguments = ["-scene", "goShip", "-fixture", "firstDay"]
        app.launch()
        let count = app.staticTexts["goShip.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        XCTAssertEqual(count.label, "0 of 3 commits")
        XCTAssertEqual(app.images["goShip.flame"].label, "Unlit flame")
        XCTAssertFalse(app.buttons["onboarding.continue"].exists)
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-scene", "goShip", "-fixture", "threeOfFive"]
        app.launch()
        let lit = app.staticTexts["goShip.count"]
        XCTAssertTrue(lit.waitForExistence(timeout: 15))
        XCTAssertEqual(lit.label, "3 of 5 commits")
        XCTAssertEqual(app.images["goShip.flame"].label, "Lit flame")
        XCTAssertEqual(app.staticTexts["goShip.line"].label, "2 more to unlock")
    }

    // MARK: Helpers

    /// The whole app on a new install's data, starting onboarding afresh.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        // Notifications allowed already: the paywall's purchase goes
        // straight on, without the trial reminder's step.
        app.launchArguments = ["-fixture", "notSetUp", "-notifications", "allowed"]
        app.launch()
        return app
    }

    /// Quits and opens the app again, keeping the onboarding progress.
    @MainActor
    private func relaunch(_ app: XCUIApplication) -> XCUIApplication {
        app.terminate()
        let again = XCUIApplication()
        again.launchArguments = ["-fixture", "notSetUp", "-keepOnboarding", "-notifications", "allowed"]
        again.launch()
        return again
    }

    @MainActor
    private func expect(_ app: XCUIApplication, at step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.step.\(step)"].waitForExistence(timeout: 15),
                      "Expected step \(step)", file: file, line: line)
    }

    /// Goes on from `step`: Continue, and on steps 9 to 11 (#111) the fake
    /// Screen Time prompt, the fake app picker and the fake notification
    /// prompt, which shows only the first time.
    @MainActor
    private func pass(_ app: XCUIApplication, _ step: String, file: StaticString = #filePath, line: UInt = #line) {
        next(app, file: file, line: line)
        switch step {
        case "screenTime":
            let prompt = app.alerts.firstMatch
            XCTAssertTrue(prompt.waitForExistence(timeout: 5), file: file, line: line)
            prompt.buttons["Continue"].tap()
        case "chooseApps":
            let pick = app.buttons["setup.fakePicker.pick"]
            XCTAssertTrue(pick.waitForExistence(timeout: 5), file: file, line: line)
            pick.tap()
        case "notifications":
            let prompt = app.alerts.firstMatch
            if prompt.waitForExistence(timeout: 2) { prompt.buttons["Allow"].tap() }
        default:
            break
        }
    }

    /// Continue on a placeholder step, once the page before has gone. The
    /// practice's locks ship their commits first (`shipPractice`).
    @MainActor
    private func next(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        if app.shipPractice() { return }
        app.only("onboarding.continue", .button, file: file, line: line).tap()
    }

    /// Buys the fixture's yearly plan on the paywall, which a fixture sells
    /// at once.
    @MainActor
    private func subscribe(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["paywall.subscribe"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), file: file, line: line)
        button.tap()
    }

    /// The progress as VoiceOver reads its value.
    @MainActor
    private func progress(_ app: XCUIApplication) -> String? {
        app.descendants(matching: .any)["onboarding.progress"].value as? String
    }
}
