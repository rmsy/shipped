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
        let app = launch(scene: "today", fixture: "goalMet")
        XCTAssertTrue(app.descendants(matching: .any)["scene.today"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["launch-problem"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    /// A lone scene follows its fixture's changes, so a simulated commit
    /// shows at once.
    @MainActor
    func testASimulatedCommitCountsInALoneScene() {
        let app = launch(scene: "today", fixture: "threeOfFive")
        let count = app.descendants(matching: .any)["today.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        XCTAssertTrue(count.label.hasPrefix("3 "), count.label)

        app.buttons["Simulate commit"].tap()
        let four = NSPredicate(format: "label BEGINSWITH %@", "4 ")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: four, evaluatedWith: count)], timeout: 5), .completed,
                       count.label)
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
        launch(arguments: ["-fixture", fixture])
    }

    @MainActor
    private func launch(scene: String, fixture: String) -> XCUIApplication {
        launch(arguments: ["-scene", scene, "-fixture", fixture])
    }

    @MainActor
    private func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }
}
