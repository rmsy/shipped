// SceneLaunchTests.swift
import XCTest

/// Every registered scene opens alone on each of its fixtures, and the app
/// on a fixture opens on the right first screen.
final class SceneLaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The scene list's "scene/fixture" pairs, read from the app itself so
    /// a new scene is tested without touching this file.
    @MainActor
    private func registeredScenes() -> [(scene: String, fixture: String)] {
        let app = XCUIApplication()
        app.launchArguments = ["-scenes"]
        app.launch()
        let manifest = app.staticTexts["scene-manifest"]
        XCTAssertTrue(manifest.waitForExistence(timeout: 30), "The scene list didn't open")
        let pairs = manifest.label.split(separator: ",").compactMap { pair -> (String, String)? in
            let parts = pair.split(separator: "/")
            guard parts.count == 2 else { return nil }
            return (String(parts[0]), String(parts[1]))
        }
        app.terminate()
        return pairs
    }

    @MainActor
    func testEverySceneLaunchesWithEachOfItsFixtures() {
        let scenes = registeredScenes()
        XCTAssertGreaterThan(scenes.count, 20, "The scene list is missing scenes")
        let app = XCUIApplication()
        continueAfterFailure = true
        for (scene, fixture) in scenes {
            app.launchArguments = ["-scene", scene, "-fixture", fixture]
            app.launch()
            let marker = app.descendants(matching: .any)["scene.\(scene)"]
            XCTAssertTrue(marker.waitForExistence(timeout: 15), "\(scene) didn't open on \(fixture)")
            XCTAssertFalse(app.staticTexts["launch-problem"].exists, "\(scene) on \(fixture)")
        }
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
