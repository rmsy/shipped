// OnboardingWalk.swift
// What the onboarding UI tests share: finding the step on screen, and how
// a walk through the flow finishes each step.
import XCTest

/// How a walk through the flow, on fixture data, finishes each step once
/// it is alone on screen. Continue is the default; a step that finishes
/// another way, or asks for more after Continue, has its line here. A step
/// ticket adds its own.
enum OnboardingWalk {
    /// `page` is the step's page, the only one on screen; `firstTime` is
    /// whether the walk is on this step for the first time since launch.
    typealias Finish = @MainActor (_ app: XCUIApplication, _ page: XCUIElement, _ firstTime: Bool) -> Void

    @MainActor static let finishes: [String: Finish] = [
        // The practice's lock: its three commits finish it.
        "practiceLocked": { _, page, _ in
            for _ in 0..<3 { page.only("practice.ship", .button).tap() }
        },
        // Day two: its last commit, unless it shipped before, then Continue,
        // which comes in only once that commit ships.
        "practiceDayTwo": { _, page, _ in
            if page.buttons["practice.ship"].exists { page.only("practice.ship", .button).tap() }
            tapContinue(on: page)
        },
        // The promise is signed first.
        "promise": { _, page, _ in
            sign(on: page)
            tapContinue(on: page)
        },
        // Steps 9 to 11: the fake system prompt or picker after Continue.
        "screenTime": { app, page, _ in
            tapContinue(on: page)
            app.answerFakePrompt("Continue")
        },
        "chooseApps": { app, page, _ in
            tapContinue(on: page)
            app.pickFakeApps()
        },
        // The fake notification prompt shows once each launch, as iOS's does.
        "notifications": { app, page, firstTime in
            tapContinue(on: page)
            if firstTime { app.answerFakePrompt("Allow") }
        },
        // The fixture's yearly plan, which a fixture sells at once.
        "paywall": { _, page, _ in
            page.only("paywall.subscribe", .button).tap()
        },
    ]

    /// Draws across the promise's line.
    @MainActor static func sign(on page: XCUIElement) {
        let pad = page.only("promise.pad")
        pad.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)))
    }

    /// The default: the one Continue on the page.
    @MainActor static func tapContinue(on page: XCUIElement) {
        page.only("onboarding.continue", .button).tap()
    }
}

extension XCUIApplication {
    /// `step`'s page, once it is the only step on screen. The flow moves
    /// on a moment after a tap, so until then the page before is still the
    /// only one, and a tap there would be lost.
    @MainActor
    func onboardingPage(_ step: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let marker = "onboarding.step.\(step)"
        let page = descendants(matching: .any)[marker]
        XCTAssertTrue(page.waitForExistence(timeout: 15), "Expected step \(step)", file: file, line: line)
        let others = descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier != %@", "onboarding.step.", marker))
        let alone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 0"), object: others)
        XCTAssertEqual(XCTWaiter().wait(for: [alone], timeout: 5), .completed,
                       "Expected step \(step) alone", file: file, line: line)
        return page
    }

    /// Finishes `step` as `OnboardingWalk` says, once it is alone on screen.
    @MainActor
    func finishOnboardingStep(_ step: String, firstTime: Bool = true,
                              file: StaticString = #filePath, line: UInt = #line) {
        let page = onboardingPage(step, file: file, line: line)
        if let finish = OnboardingWalk.finishes[step] {
            finish(self, page, firstTime)
        } else {
            OnboardingWalk.tapContinue(on: page)
        }
    }

    /// Taps a button of a fake system prompt.
    @MainActor
    func answerFakePrompt(_ button: String, file: StaticString = #filePath, line: UInt = #line) {
        let alert = alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Expected a prompt", file: file, line: line)
        alert.buttons[button].tap()
    }

    /// Picks apps in the fake app picker.
    @MainActor
    func pickFakeApps(file: StaticString = #filePath, line: UInt = #line) {
        let pick = buttons["setup.fakePicker.pick"]
        XCTAssertTrue(pick.waitForExistence(timeout: 5), file: file, line: line)
        pick.tap()
    }
}

extension XCUIElement {
    /// The one element inside with `identifier`, once a page on its way
    /// out no longer shows its own.
    @MainActor
    func only(_ identifier: String, _ type: XCUIElement.ElementType = .any,
              file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let query = descendants(matching: type).matching(identifier: identifier)
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: query)
        XCTAssertEqual(XCTWaiter().wait(for: [one], timeout: 5), .completed,
                       "Expected one \(identifier)", file: file, line: line)
        return query.firstMatch
    }
}
