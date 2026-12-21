// ProblemsUITests.swift
import XCTest

/// When something is off (#123): each state from its fixture, and its exit.
/// The problem screens open in the whole app, in place of the tabs, so
/// their exit shows the tabs again; the cards open in Today alone. GitHub's
/// pages and Apple's Screen Time prompt are fakes on fixture data. Screen
/// Time really turned off in iOS Settings needs a device (#134).
final class ProblemsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testReconnectingGitHubGoesBackToToday() {
        let app = launch(["-fixture", "reconnectGitHub"])
        fix(app, on: "problem.reconnectGitHub")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.firstMatch.buttons.element(boundBy: 0).isSelected)
    }

    @MainActor
    func testConnectingGitHubGoesBackToToday() {
        let app = launch(["-fixture", "gitHubNotConnected"])
        fix(app, on: "problem.gitHubNotConnected")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheAppInstalledNowhereOffersConnectingGitHub() {
        let app = launch(["-fixture", "appNotInstalled"])
        fix(app, on: "problem.gitHubNotConnected")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTurningScreenTimeBackOnGoesBackToToday() {
        let app = launch(["-fixture", "screenTimeOff"])
        fix(app, on: "problem.screenTimeOff")
        app.answerFakePrompt("Continue")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDecliningScreenTimeOffersSettings() {
        let app = launch(["-fixture", "screenTimeOff"])
        fix(app, on: "problem.screenTimeOff")
        app.answerFakePrompt("Don’t Allow")
        XCTAssertTrue(app.buttons["problem.openSettings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["problem.screenTimeOff"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    @MainActor
    func testUnreadableAppsCardOpensLockedApps() {
        let app = launch(["-scene", "today", "-fixture", "appsUnreadable"])
        let action = app.buttons["problem.appsUnreadable.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 15))
        action.tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.page.lockedApps"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRegistrationCardGoesOnceATryWorks() {
        let app = launch(["-scene", "today", "-fixture", "registrationFailing"])
        let action = app.buttons["problem.registration.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 15))
        action.tap()
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: gone, evaluatedWith: action)], timeout: 5), .completed)
    }

    /// Waits for the problem screen `marker`, with no tabs, and taps its
    /// button.
    @MainActor
    private func fix(_ app: XCUIApplication, on marker: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.descendants(matching: .any)[marker].waitForExistence(timeout: 15), file: file, line: line)
        XCTAssertFalse(app.tabBars.firstMatch.exists, file: file, line: line)
        app.buttons["problem.fix"].tap()
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }
}
