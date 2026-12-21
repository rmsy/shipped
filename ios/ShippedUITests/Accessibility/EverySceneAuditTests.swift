// EverySceneAuditTests.swift
import XCTest

/// Every scene in `SceneRegistry`, on each of its fixtures, passes the
/// accessibility audit at the default text size and at the largest
/// accessibility size. The scene launcher's list (`-scenes`) names every
/// scene and fixture, so a scene added to the registry is audited without
/// changing this test. Each is opened alone, with `-scene <name> -fixture
/// <name>`. A scene that still shows its `ScreenStub` is skipped, so a
/// screen is audited from the pull request that builds it.
///
/// It runs on demand, in the `audit` lane, not with every pull request's UI
/// tests. To audit some scenes only, name them in `TEST_RUNNER_AUDIT_SCENES`
/// ("today share"); the runner sees it as `AUDIT_SCENES`.
final class EverySceneAuditTests: XCTestCase {
    private static let textSizes = [
        "UICTContentSizeCategoryL",
        "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    /// The scenes `RecapSequence` draws.
    private static let recapScenes: Set = ["recap", "afterTheGoal"]

    override func setUp() {
        // Report every finding on every scene, not only the first.
        continueAfterFailure = true
    }

    @MainActor
    func testEverySceneAtTheDefaultAndLargestTextSizes() {
        assertExemptionsAreComplete()
        let only = Set((ProcessInfo.processInfo.environment["AUDIT_SCENES"] ?? "")
            .split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init))
        let started = Date()

        var pairs = manifest()
        XCTAssertFalse(pairs.isEmpty, "The scene list names no scenes.")
        if !only.isEmpty {
            let unknown = only.subtracting(pairs.map(\.scene))
            XCTAssertTrue(unknown.isEmpty, "No scene is named \(unknown.sorted().joined(separator: ", ")).")
            pairs = pairs.filter { only.contains($0.scene) }
        }

        var audited: [String] = []
        var stubs: [String] = []
        for pair in pairs {
            // A stub doesn't change with the text size, so the first launch
            // tells whether to audit at all.
            for (index, textSize) in Self.textSizes.enumerated() {
                let app = launch(pair, textSize: textSize)
                guard app.descendants(matching: .any)["scene.\(pair.scene)"].waitForExistence(timeout: 15) else {
                    XCTFail("\(pair.key) didn't open at \(textSize).")
                    continue
                }
                if index == 0, app.descendants(matching: .any)["screen.stub"].exists {
                    stubs.append(pair.key)
                    break
                }
                if Self.recapScenes.contains(pair.scene) {
                    waitForRecapToSettle(app, pair: pair, textSize: textSize)
                }
                XCTContext.runActivity(named: "Audit \(pair.key) at \(textSize)") { _ in
                    assertAccessible(app, scene: pair.scene)
                }
                if index == 0 { audited.append(pair.key) }
            }
        }

        let summary = """
        Accessibility audit of \(pairs.count) scenes and fixtures in \(Int(Date().timeIntervalSince(started))) s.
        Audited at both sizes (\(audited.count)): \(audited.joined(separator: ", "))
        Skipped as stubs (\(stubs.count)): \(stubs.joined(separator: ", "))
        """
        print(summary)
        let attachment = XCTAttachment(string: summary)
        attachment.name = "Scenes audited"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Every scene and fixture, as the scene list names them.
    @MainActor
    private func manifest() -> [ScenePair] {
        let app = XCUIApplication()
        app.launchArguments = ["-scenes"]
        app.launch()
        let list = app.descendants(matching: .any)["scenes.manifest"]
        guard list.waitForExistence(timeout: 15), let value = list.value as? String else { return [] }
        return value.split(separator: " ").compactMap(ScenePair.init)
    }

    /// Waits until the recap has stopped moving. It plays by itself, then
    /// fades in "Well done." and its buttons, and an audit that looks partway
    /// through a fade fails their contrast (#421).
    @MainActor
    private func waitForRecapToSettle(_ app: XCUIApplication, pair: ScenePair, textSize: String) {
        // Every page ends with one of these. They exist as soon as they
        // start to fade in.
        let button = app.buttons.matching(
            NSPredicate(format: "identifier IN %@", ["recap.continue", "recap.done"])
        ).firstMatch
        guard button.waitForExistence(timeout: 15) else {
            XCTFail("\(pair.key) never showed its buttons at \(textSize).")
            return
        }
        // Longer than the fade (0.3 s) and than the streak page's number,
        // which rolls over 1.25 s after the page opens.
        Thread.sleep(forTimeInterval: 1.5)
    }

    @MainActor
    private func launch(_ pair: ScenePair, textSize: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-scene", pair.scene, "-fixture", pair.fixture,
            "-UIPreferredContentSizeCategoryName", textSize,
        ]
        app.launch()
        return app
    }
}

/// One scene on one fixture, from the scene list's "scene/fixture".
private struct ScenePair {
    let scene: String
    let fixture: String

    var key: String { "\(scene)/\(fixture)" }

    init?(_ key: Substring) {
        let parts = key.split(separator: "/")
        guard parts.count == 2 else { return nil }
        scene = String(parts[0])
        fixture = String(parts[1])
    }
}
