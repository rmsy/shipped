// FlowTests.swift
import XCTest

/// The onboarding flow with its placeholder steps: forward and back, resuming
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

        // Forward through every step, and back one from each.
        for (index, step) in steps.enumerated().dropLast() {
            expect(app, at: step)
            if index > 0 {
                back.tap()
                expect(app, at: steps[index - 1])
                next(app)
                expect(app, at: step)
            }
            next(app)
        }
        expect(app, at: "goShip")
        XCTAssertEqual(progress(app), "Step 13 of 13")
        XCTAssertFalse(app.buttons["onboarding.continue"].exists)

        // Go ship has Back too, as in the prototype.
        back.tap()
        expect(app, at: "paywall")
        next(app)
        expect(app, at: "goShip")

        // A tab leaves the flow for the app's own tabs.
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5))
        XCTAssertEqual(tabBar.buttons.count, 3)
        tabBar.buttons.element(boundBy: 1).tap()
        let flow = app.descendants(matching: .any)["root.onboarding"]
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: flow)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.tabBars.firstMatch.buttons.element(boundBy: 1).isSelected)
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
        for _ in 0..<3 { next(app) }
        expect(app, at: "paywall")

        app = relaunch(app)
        expect(app, at: "paywall")
        // Back after resuming still goes to the step before.
        app.buttons["onboarding.back"].tap()
        expect(app, at: "notifications")
    }

    @MainActor
    func testAFixtureCommitLightsTheFlame() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "goShip", "-fixture", "firstDay"]
        app.launch()

        let count = app.staticTexts["goShip.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        XCTAssertEqual(count.label, "0 of 3 commits")
        XCTAssertEqual(app.images["goShip.flame"].label, "Unlit flame")
        XCTAssertFalse(app.buttons["onboarding.continue"].exists)

        app.buttons["Simulate commit"].tap()
        let lit = NSPredicate(format: "label == %@", "1 of 3 commits")
        expectation(for: lit, evaluatedWith: count)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.images["goShip.flame"].label, "Lit flame")
        XCTAssertEqual(app.staticTexts["goShip.line"].label, "2 more to unlock")
    }

    // MARK: Helpers

    /// The whole app on a new install's data, starting onboarding afresh.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "notSetUp"]
        app.launch()
        return app
    }

    /// Quits and opens the app again, keeping the onboarding progress.
    @MainActor
    private func relaunch(_ app: XCUIApplication) -> XCUIApplication {
        app.terminate()
        let again = XCUIApplication()
        again.launchArguments = ["-fixture", "notSetUp", "-keepOnboarding"]
        again.launch()
        return again
    }

    @MainActor
    private func expect(_ app: XCUIApplication, at step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.step.\(step)"].waitForExistence(timeout: 15),
                      "Expected step \(step)", file: file, line: line)
    }

    /// Continue on a placeholder step, once the page before has gone.
    @MainActor
    private func next(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let buttons = app.buttons.matching(identifier: "onboarding.continue")
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: buttons)
        XCTAssertEqual(XCTWaiter().wait(for: [one], timeout: 5), .completed, file: file, line: line)
        buttons.firstMatch.tap()
    }

    /// The progress as VoiceOver reads its value.
    @MainActor
    private func progress(_ app: XCUIApplication) -> String? {
        app.descendants(matching: .any)["onboarding.progress"].value as? String
    }
}
