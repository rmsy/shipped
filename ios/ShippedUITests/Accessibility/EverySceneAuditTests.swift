// EverySceneAuditTests.swift
import XCTest

/// Every scene in `SceneRegistry`, on each of its fixtures, passes the
/// accessibility audit at the default text size and at the largest
/// accessibility size. Each size is one launch that walks the scene
/// launcher's list (`-scenes`) and opens each scene from it, so a scene added
/// to the registry is audited without changing this test. A scene that still
/// shows its `ScreenStub` is skipped, so a screen is audited from the pull
/// request that builds it.
///
/// To audit one scene, set `TEST_RUNNER_AUDIT_SCENE=<name>` when running the
/// UI tests; the runner sees it as `AUDIT_SCENE`.
final class EverySceneAuditTests: XCTestCase {
    private static let openerPrefix = "scenes.open."

    override func setUp() {
        // Report every finding on every scene, not only the first.
        continueAfterFailure = true
    }

    @MainActor
    func testEverySceneAtTheDefaultTextSize() {
        auditEveryScene(textSize: "UICTContentSizeCategoryL")
    }

    @MainActor
    func testEverySceneAtTheLargestAccessibilitySize() {
        auditEveryScene(textSize: "UICTContentSizeCategoryAccessibilityXXXL")
    }

    @MainActor
    private func auditEveryScene(textSize: String) {
        assertExemptionsAreComplete()
        let only = ProcessInfo.processInfo.environment["AUDIT_SCENE"].flatMap { $0.isEmpty ? nil : $0 }
        let started = Date()

        let app = XCUIApplication()
        app.launchArguments = ["-scenes", "-UIPreferredContentSizeCategoryName", textSize]
        app.launch()
        let count = element("scenes.count", in: app)
        guard count.waitForExistence(timeout: 15), let expected = Int(count.label.prefix(while: \.isNumber)) else {
            XCTFail("The scene list didn't open, or doesn't say how many scenes and fixtures it has.")
            return
        }

        var seen: Set<String> = []
        var audited: [String] = []
        var stubs: [String] = []
        var pagesWithNothingNew = 0
        while seen.count < expected, pagesWithNothingNew < 4 {
            let before = seen.count
            for identifier in visibleOpeners(in: app) {
                let key = String(identifier.dropFirst(Self.openerPrefix.count))
                guard !seen.contains(key) else { continue }
                let scene = String(key.prefix { $0 != "/" })
                if let only, scene != only {
                    seen.insert(key)
                    continue
                }
                let opener = element(identifier, in: app)
                // Under the navigation bar or the bottom edge: it is opened
                // from the page where it shows whole.
                guard opener.isHittable else { continue }
                seen.insert(key)
                opener.tap()
                if audit(key, scene: scene, in: app) {
                    audited.append(key)
                } else {
                    stubs.append(key)
                }
                close(app)
            }
            pagesWithNothingNew = seen.count == before ? pagesWithNothingNew + 1 : 0
            if seen.count < expected { nextPage(app) }
        }

        XCTAssertEqual(seen.count, expected, "The walk reached \(seen.count) of \(expected) scenes and fixtures.")
        if let only {
            XCTAssertFalse(audited.isEmpty, "No built scene is named “\(only)”.")
        }
        let summary = """
        Accessibility audit at \(textSize), in \(Int(Date().timeIntervalSince(started))) s.
        Audited (\(audited.count)): \(audited.joined(separator: ", "))
        Skipped as stubs (\(stubs.count)): \(stubs.joined(separator: ", "))
        """
        print(summary)
        let attachment = XCTAttachment(string: summary)
        attachment.name = "Scenes audited at \(textSize)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Audits the scene the list just opened. False when it is still a stub.
    @MainActor
    private func audit(_ key: String, scene: String, in app: XCUIApplication) -> Bool {
        guard element("scene.\(scene)", in: app).waitForExistence(timeout: 10) else {
            XCTFail("\(key) didn't open from the scene list.")
            return true
        }
        if element("screen.stub", in: app).exists { return false }
        XCTContext.runActivity(named: "Audit \(key)") { _ in
            // The launcher's own list and close button aren't part of the scene.
            assertAccessible(app, scene: scene, ignoring: { $0.identifier.hasPrefix("scenes.") })
        }
        return true
    }

    @MainActor
    private func close(_ app: XCUIApplication) {
        let close = element("scenes.close", in: app)
        guard close.waitForExistence(timeout: 5) else {
            XCTFail("The scene's close button didn't show.")
            return
        }
        close.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "The scene didn't close.")
    }

    /// The scene list's buttons on screen now, top to bottom, by identifier.
    @MainActor
    private func visibleOpeners(in app: XCUIApplication) -> [String] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [(identifier: String, top: CGFloat)] = []
        func collect(_ snapshot: XCUIElementSnapshot) {
            if snapshot.identifier.hasPrefix(Self.openerPrefix) {
                found.append((snapshot.identifier, snapshot.frame.minY))
            }
            snapshot.children.forEach(collect)
        }
        collect(root)
        var unique: Set<String> = []
        return found.sorted { $0.top < $1.top }.map { $0.identifier }.filter { unique.insert($0).inserted }
    }

    /// Scrolls the list half a screen, slowly, so no row is flung past.
    @MainActor
    private func nextPage(_ app: XCUIApplication) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
