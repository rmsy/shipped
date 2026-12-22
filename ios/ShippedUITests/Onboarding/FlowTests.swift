// FlowTests.swift
import XCTest

/// The onboarding flow, with GitHub connected and the paywall's plan sold
/// at once, as a fixture does: forward and back, resuming after quitting,
/// and Go ship's flame. Each step is finished as
/// `OnboardingWalk` says.
final class FlowTests: XCTestCase {
    private let steps = [
        "distractions", "practiceLocked", "practiceUnlocked", "practiceDayTwo",
        "connectGitHub", "dailyGoal", "promise", "countingDays",
        "screenTime", "chooseApps", "notifications", "paywall", "goShip",
    ]

    /// Steps the flow skips, going back too, once they are passed.
    private static let satisfied: Set<String> = ["connectGitHub", "screenTime"]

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

        // Forward through every step, and back one from each. Back skips a
        // step that is satisfied, as connecting GitHub is once an account is
        // linked and Screen Time once it is allowed.
        var passed: Set<String> = []
        func pass(_ step: String) {
            app.finishOnboardingStep(step, firstTime: !passed.contains(step))
            passed.insert(step)
        }
        for (index, step) in steps.enumerated().dropLast() {
            expect(app, at: step)
            if index > 0 {
                back.tap()
                let skipped = passed.intersection(Self.satisfied)
                let previous = steps[..<index].last { !skipped.contains($0) } ?? steps[0]
                expect(app, at: previous)
                pass(previous)
                expect(app, at: step)
            }
            pass(step)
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
        // GitHub is connected and Screen Time allowed, so nothing is off.
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["root.problem"].exists)
    }

    @MainActor
    func testQuittingResumesAtTheFirstUnfinishedStep() {
        var app = launch()
        for step in steps[0..<4] { app.finishOnboardingStep(step) }
        expect(app, at: "connectGitHub")

        app = relaunch(app)
        for step in steps[4..<8] { app.finishOnboardingStep(step) }
        expect(app, at: "screenTime")

        app = relaunch(app)
        for step in steps[8..<11] { app.finishOnboardingStep(step) }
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
        _ = app.onboardingPage(step, file: file, line: line)
    }

    /// The progress as VoiceOver reads its value.
    @MainActor
    private func progress(_ app: XCUIApplication) -> String? {
        app.descendants(matching: .any)["onboarding.progress"].value as? String
    }
}
