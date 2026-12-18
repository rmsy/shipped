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

    /// Steps the flow skips, going back too, once they are passed.
    private static let satisfied: Set<String> = ["screenTime"]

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
        // step that is satisfied, as Screen Time is once it is allowed.
        var passed: Set<String> = []
        func pass(_ step: String) {
            next(app, on: step)
            app.passSetupStep(step, firstTime: !passed.contains(step))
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
            if step == "paywall" { subscribe(app) } else { pass(step) }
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
        for step in steps[0..<4] { next(app, on: step) }
        expect(app, at: "connectGitHub")

        app = relaunch(app)
        for step in steps[4..<8] { next(app, on: step) }
        expect(app, at: "screenTime")

        app = relaunch(app)
        for step in steps[8..<11] {
            next(app, on: step)
            app.passSetupStep(step, firstTime: true)
        }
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

    /// Continue on `step`, once it is the only step on screen. The flow
    /// moves on a moment after a tap, so until then the page before is
    /// still the only one, and a tap there would be lost. The practice's
    /// locks ship their commits first (`shipPractice`).
    @MainActor
    private func next(_ app: XCUIApplication, on step: String, file: StaticString = #filePath, line: UInt = #line) {
        let marker = "onboarding.step.\(step)"
        expect(app, at: step, file: file, line: line)
        let others = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier != %@", "onboarding.step.", marker))
        let alone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 0"), object: others)
        XCTAssertEqual(XCTWaiter().wait(for: [alone], timeout: 5), .completed,
                       "Expected step \(step) alone", file: file, line: line)
        if app.shipPractice() { return }
        // Day two's Continue comes in only once its last commit ships.
        let button = app.descendants(matching: .any)[marker].buttons.matching(identifier: "onboarding.continue")
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [one], timeout: 5), .completed,
                       "Expected one Continue on \(step)", file: file, line: line)
        button.firstMatch.tap()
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
