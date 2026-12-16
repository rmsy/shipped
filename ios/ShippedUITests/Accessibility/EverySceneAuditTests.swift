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
/// To audit one scene, set `TEST_RUNNER_AUDIT_SCENE=<name>` when running the
/// UI tests; the runner sees it as `AUDIT_SCENE`.
final class EverySceneAuditTests: XCTestCase {
    private static let textSizes = [
        "UICTContentSizeCategoryL",
        "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    override func setUp() {
        // Report every finding on every scene, not only the first.
        continueAfterFailure = true
    }

    @MainActor
    func testEverySceneAtTheDefaultAndLargestTextSizes() {
        assertExemptionsAreComplete()
        let only = ProcessInfo.processInfo.environment["AUDIT_SCENE"].flatMap { $0.isEmpty ? nil : $0 }
        let started = Date()

        var pairs = manifest()
        XCTAssertFalse(pairs.isEmpty, "The scene list names no scenes.")
        if let only {
            pairs = pairs.filter { $0.scene == only }
            XCTAssertFalse(pairs.isEmpty, "No scene is named “\(only)”.")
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
