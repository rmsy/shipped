// SceneRenderTests.swift
import SwiftUI
import UIKit
import XCTest
@testable import Shipped

/// Every registered scene renders on each of its fixtures, at the default
/// text size in light and the largest accessibility size in dark. A scene
/// that reads something its host doesn't provide, or traps, fails here in
/// seconds; one real launch in `SceneLaunchTests` covers the launcher.
@MainActor
final class SceneRenderTests: XCTestCase {
    private let looks: [(ColorScheme, DynamicTypeSize)] = [(.light, .large), (.dark, .accessibility5)]

    func testEverySceneRendersOnEachOfItsFixtures() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        for pair in SceneRegistry.manifest {
            let parts = pair.split(separator: "/").map(String.init)
            XCTAssertEqual(parts.count, 2, pair)
            let resolved = try XCTUnwrap(SceneLauncher.resolve(scene: parts[0], fixture: parts[1]), pair)
            for (scheme, size) in looks {
                let scene = SceneHost(entry: resolved.entry, fixture: resolved.fixture)
                    .environment(\.colorScheme, scheme)
                    .environment(\.dynamicTypeSize, size)
                let controller = UIHostingController(rootView: scene)
                window.rootViewController = controller
                controller.view.layoutIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                let fitted = controller.sizeThatFits(in: window.bounds.size)
                XCTAssertGreaterThan(fitted.width, 0, "\(pair) \(scheme) \(size)")
                XCTAssertGreaterThan(fitted.height, 0, "\(pair) \(scheme) \(size)")
            }
        }
    }

    func testTheLauncherResolvesNamesAndDefaults() throws {
        let named = try XCTUnwrap(SceneLauncher.resolve(scene: "today", fixture: "goalMet"))
        XCTAssertEqual(named.entry.name, "today")
        XCTAssertEqual(named.fixture, .goalMet)
        let first = try XCTUnwrap(SceneLauncher.resolve(scene: "today", fixture: nil))
        XCTAssertEqual(first.fixture, SceneRegistry.entry(named: "today")?.fixtures.first)
        XCTAssertNil(SceneLauncher.resolve(scene: "nowhere", fixture: nil))
        XCTAssertNil(SceneLauncher.resolve(scene: "today", fixture: "nothing"))
    }

    /// A window on the test host's scene, a phone's size.
    private static func window() -> UIWindow {
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: frame)
        window.frame = frame
        window.isHidden = false
        return window
    }
}
