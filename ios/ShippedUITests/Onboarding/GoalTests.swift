// GoalTests.swift
import XCTest

/// Onboarding steps 5 to 8 on fixture data, outside the flow
/// (`-scene onboardingGoalSteps`), which ends on what they saved. GitHub is
/// faked: it is cancelled, then installed nowhere, then offline, then
/// connects.
final class GoalTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testFromConnectingToTheDaysThatCount() {
        let app = launch(scene: "onboardingGoalSteps")
        expect(app, at: "connectGitHub")
        let info = app.staticTexts["setup.info"]
        let offer = "See your commits from the last 28 days."
        XCTAssertEqual(info.label, offer)

        // Cancelled: the step as it was.
        tapContinue(app)
        XCTAssertTrue(app.buttons["onboarding.continue"].waitForEnabled())
        XCTAssertEqual(info.label, offer)

        // Installed nowhere, then offline: each says so, with the button
        // still there.
        tapContinue(app)
        expectChange(of: info, from: offer)
        let nowhere = info.label
        tapContinue(app)
        expectChange(of: info, from: nowhere)
        XCTAssertNotEqual(info.label, offer)
        expect(app, at: "connectGitHub")

        tapContinue(app)
        expect(app, at: "dailyGoal")
        XCTAssertEqual(value(of: dial(app)), "5 commits a day, Serious")
        XCTAssertTrue(app.staticTexts["goal.history"].label.hasSuffix("15 of the last 28 days."),
                      app.staticTexts["goal.history"].label)

        // Down to 1, which is as low as it goes.
        for _ in 0..<5 { tapDial(app, at: 0.08) }
        expectDial(app, "1 commit a day, Casual")
        tapContinue(app)

        // The promise says the goal, and waits for a signature.
        expect(app, at: "promise")
        XCTAssertEqual(app.descendants(matching: .any)["promise.words"].label, "I promise to ship 1 commit a day.")
        let promise = app.buttons["onboarding.continue"]
        XCTAssertFalse(promise.isEnabled)
        XCTAssertFalse(app.buttons["promise.clear"].exists)
        OnboardingWalk.sign(on: app)
        XCTAssertTrue(promise.waitForEnabled())

        // Clear starts over.
        app.buttons["promise.clear"].tap()
        XCTAssertFalse(promise.isEnabled)
        OnboardingWalk.sign(on: app)
        XCTAssertTrue(promise.waitForEnabled())
        promise.tap()

        // Monday to Friday to start; Saturday on, Monday off.
        expect(app, at: "countingDays")
        for day in ["monday", "tuesday", "wednesday", "thursday", "friday"] {
            XCTAssertTrue(self.day(app, day).isSelected, day)
        }
        XCTAssertFalse(day(app, "saturday").isSelected)
        XCTAssertFalse(day(app, "sunday").isSelected)
        day(app, "saturday").tap()
        day(app, "monday").tap()
        XCTAssertTrue(day(app, "saturday").isSelected)
        XCTAssertFalse(day(app, "monday").isSelected)
        tapContinue(app)

        expect(app, at: "saved")
        XCTAssertEqual(saved(app, "accounts"), "mona-oss")
        XCTAssertEqual(saved(app, "goal"), "1")
        XCTAssertEqual(saved(app, "days"), "tuesday, wednesday, thursday, friday, saturday")
    }

    /// Dragging moves the goal, and a throw stops at the most it can be.
    @MainActor
    func testDraggingTheGoalUpToTheMaximum() {
        let app = launch(scene: "onboardingDailyGoal")
        let dial = dial(app)
        XCTAssertTrue(dial.waitForExistence(timeout: 15))
        func drag(_ from: CGFloat, _ to: CGFloat) {
            dial.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.4))
                .press(forDuration: 0.05, thenDragTo: dial.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.4)),
                       withVelocity: .fast, thenHoldForDuration: 0)
        }
        drag(0.8, 0.3)
        XCTAssertNotEqual(value(of: dial), "5 commits a day, Serious")

        for _ in 0..<60 where !value(of: dial).hasPrefix("100 ") { drag(0.95, 0.05) }
        expectDial(app, "100 commits a day, Intense")
        drag(0.95, 0.05)
        expectDial(app, "100 commits a day, Intense")
    }

    /// Without the last 28 days the step is the number alone.
    @MainActor
    func testTheGoalWithoutHistory() {
        let app = launch(scene: "onboardingDailyGoalNoHistory")
        XCTAssertTrue(dial(app).waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["goal.history"].exists)
        tapDial(app, at: 0.92)
        expectDial(app, "6 commits a day, Serious")
        XCTAssertTrue(app.buttons["onboarding.continue"].isEnabled)
    }

    /// Initials stand in for a drawn signature.
    @MainActor
    func testTypingInitials() {
        let app = launch(scene: "onboardingPromise")
        let promise = app.buttons["onboarding.continue"]
        XCTAssertTrue(promise.waitForExistence(timeout: 15))
        app.buttons["promise.type"].tap()
        let field = app.textFields["promise.initials"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(promise.isEnabled)
        field.tap()
        field.typeText("IM")
        XCTAssertTrue(promise.waitForEnabled())
        app.buttons["promise.clear"].tap()
        XCTAssertFalse(promise.isEnabled)
    }

    /// Swiping across the week turns each day on or off; the last day on
    /// stays on.
    @MainActor
    func testSwipingTheDaysAndTheLastDayStaysOn() {
        let app = launch(scene: "onboardingDays")
        XCTAssertTrue(day(app, "monday").waitForExistence(timeout: 15))
        let days = ["monday", "tuesday", "wednesday", "thursday", "friday"]
        day(app, "monday").press(forDuration: 0.05, thenDragTo: day(app, "thursday"))
        for off in days.dropLast() { XCTAssertFalse(day(app, off).isSelected, off) }
        XCTAssertTrue(day(app, "friday").isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["days.summary"].label.hasPrefix("1 day a week"))

        // The only day left can't be turned off.
        XCTAssertFalse(day(app, "friday").isEnabled)
        day(app, "friday").tap()
        XCTAssertTrue(day(app, "friday").isSelected)

        day(app, "sunday").tap()
        XCTAssertTrue(day(app, "friday").isEnabled)
    }

    /// At the largest text size a finger moving up on the pad or the dial
    /// scrolls the page, and neither signs nor changes the goal. One moving
    /// sideways on the pad writes.
    @MainActor
    func testThePageScrollsFromThePadAndTheDialAtTheLargestText() {
        let promise = launch(scene: "onboardingPromise", textSize: Self.largestText)
        let pad = promise.descendants(matching: .any)["promise.pad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 15))
        expectScroll(of: pad)
        XCTAssertFalse(promise.buttons["promise.clear"].exists, "The scroll left ink")
        XCTAssertFalse(promise.buttons["onboarding.continue"].isEnabled)
        OnboardingWalk.sign(on: promise)
        XCTAssertTrue(promise.buttons["onboarding.continue"].waitForEnabled())
        promise.terminate()

        let goal = launch(scene: "onboardingDailyGoal", textSize: Self.largestText)
        XCTAssertTrue(dial(goal).waitForExistence(timeout: 15))
        expectScroll(of: dial(goal))
        XCTAssertEqual(value(of: dial(goal)), "5 commits a day, Serious")
    }

    // MARK: Helpers

    private static let largestText = "UICTContentSizeCategoryAccessibilityXXXL"

    /// Drags up on `element`, which moves up with its page.
    @MainActor
    private func expectScroll(of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let before = element.frame.minY
        let middle = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -200)))
        XCTAssertLessThan(element.frame.minY, before - 50, "The page didn't scroll", file: file, line: line)
    }

    @MainActor
    private func launch(scene: String, textSize: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", scene]
        if let textSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        app.launch()
        return app
    }

    @MainActor
    private func tapContinue(_ app: XCUIApplication) {
        let button = app.buttons["onboarding.continue"]
        XCTAssertTrue(button.waitForEnabled())
        button.tap()
    }

    @MainActor
    private func dial(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["goal.dial"]
    }

    /// Taps the number's row, `x` of the way across.
    @MainActor
    private func tapDial(_ app: XCUIApplication, at x: CGFloat) {
        dial(app).coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.4)).tap()
    }

    @MainActor
    private func value(of element: XCUIElement) -> String {
        element.value as? String ?? ""
    }

    @MainActor
    private func expectDial(_ app: XCUIApplication, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let shows = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: dial(app))
        XCTAssertEqual(XCTWaiter().wait(for: [shows], timeout: 5), .completed,
                       "The dial says \(self.value(of: dial(app))), not \(value)", file: file, line: line)
    }

    @MainActor
    private func expectChange(of element: XCUIElement, from label: String, file: StaticString = #filePath,
                              line: UInt = #line) {
        let changed = expectation(for: NSPredicate(format: "label != %@", label), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5), .completed,
                       "Still says \(label)", file: file, line: line)
    }

    @MainActor
    private func day(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons["days.\(name)"]
    }

    @MainActor
    private func expect(_ app: XCUIApplication, at step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts["goal.harness.\(step)"].waitForExistence(timeout: 15),
                      "Expected \(step)", file: file, line: line)
    }

    @MainActor
    private func saved(_ app: XCUIApplication, _ name: String) -> String {
        app.staticTexts["goal.saved.\(name)"].label
    }
}

private extension XCUIElement {
    func waitForEnabled(timeout: TimeInterval = 5) -> Bool {
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: self)
        return XCTWaiter().wait(for: [enabled], timeout: timeout) == .completed
    }
}
