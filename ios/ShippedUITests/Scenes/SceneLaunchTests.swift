// SceneLaunchTests.swift
import XCTest

/// The scene launcher opens a screen alone, and the app on a fixture opens
/// on the right first screen.
final class SceneLaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The launcher opens one screen alone. Every scene on each of its
    /// fixtures is rendered by `SceneRenderTests`, in seconds.
    @MainActor
    func testASceneOpensAlone() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "today", "-fixture", "goalMet"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["scene.today"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["launch-problem"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    @MainActor
    func testANewInstallOpensOnOnboarding() {
        let app = launch(fixture: "notSetUp")
        XCTAssertTrue(app.descendants(matching: .any)["root.onboarding"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    @MainActor
    func testICloudDataOpensOnTheSecondDeviceFlow() {
        let app = launch(fixture: "secondDevice")
        XCTAssertTrue(app.descendants(matching: .any)["root.secondDevice"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    @MainActor
    func testASetUpDeviceOpensOnTheThreeTabs() {
        let app = launch(fixture: "threeOfFive")
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 15))
        XCTAssertEqual(tabBar.buttons.count, 3)
        tabBar.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(tabBar.buttons.element(boundBy: 2).isSelected)
    }

    @MainActor
    func testAProblemShowsInPlaceOfTheTabs() {
        let app = launch(fixture: "reconnectGitHub")
        XCTAssertTrue(app.descendants(matching: .any)["root.problem"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    @MainActor
    private func launch(fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", fixture]
        app.launch()
        return app
    }
}
