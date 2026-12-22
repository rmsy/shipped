// StatusBarFadeTests.swift
import SwiftUI
import UIKit
import XCTest
@testable import Shipped

@MainActor
final class StatusBarFadeTests: XCTestCase {
    func testTheFadeIsShort() {
        // Under a Dynamic Island, and under a bar below it, the same.
        XCTAssertEqual(StatusBarFade(inset: 62).length, Spacing.m)
        XCTAssertEqual(StatusBarFade(inset: 106).length, Spacing.m)
        // A quarter of a small phone's status bar, and nothing without one.
        XCTAssertEqual(StatusBarFade(inset: 20).length, 5)
        XCTAssertEqual(StatusBarFade(inset: 0).length, 0)
    }

    func testOnlyContentScrolledUnderTheInsetIsCovered() {
        let fade = StatusBarFade(inset: 62)
        XCTAssertFalse(fade.covers(contentAt: 62))
        XCTAssertFalse(fade.covers(contentAt: 61.9))
        XCTAssertFalse(fade.covers(contentAt: 300))
        XCTAssertTrue(fade.covers(contentAt: 61))
        XCTAssertTrue(fade.covers(contentAt: -500))
    }

    func testScrolledContentIsHiddenBehindTheStatusBarAndWholeBelowIt() throws {
        let shot = try render(anchor: .bottom)
        XCTAssertGreaterThan(shot.inset, 0, "the test needs a phone with a status bar")
        // The page is black on white: white behind the clock, black below.
        XCTAssertGreaterThan(try shot.brightness(at: shot.inset / 2), 0.95)
        XCTAssertLessThan(try shot.brightness(at: shot.inset + 2), 0.05)
    }

    func testContentAtRestIsUntouched() throws {
        let shot = try render(anchor: .top)
        XCTAssertGreaterThan(try shot.brightness(at: shot.inset / 2), 0.95)
        XCTAssertLessThan(try shot.brightness(at: shot.inset + 2), 0.05)
        // What draws above the content, as dots flying in do, still shows.
        XCTAssertLessThan(try shot.brightness(at: shot.inset - 3), 0.05)
    }

    // MARK: - Helpers

    private struct Shot {
        let image: CGImage
        let inset: CGFloat

        /// The brightness of the middle pixel `y` points down the window.
        func brightness(at y: CGFloat) throws -> CGFloat {
            let scale = CGFloat(image.height) / StatusBarFadeTests.size.height
            let point = CGRect(x: CGFloat(image.width / 2), y: (y * scale).rounded(), width: 1, height: 1)
            let pixel = try XCTUnwrap(image.cropping(to: point))
            var gray: UInt8 = 0
            let context = try XCTUnwrap(CGContext(
                data: &gray, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return CGFloat(gray) / 255
        }
    }

    private nonisolated static let size = CGSize(width: 390, height: 844)

    /// A black page twice the window's height on white, starting at `anchor`,
    /// with a mark drawn 6 points above its top.
    private func render(anchor: UnitPoint) throws -> Shot {
        let page = GeometryReader { proxy in
            ScrollView {
                Color.black
                    .frame(height: Self.size.height * 2)
                    .overlay(alignment: .top) { Color.black.frame(height: 6).offset(y: -6) }
                    .fadesUnderStatusBar(inset: proxy.safeAreaInsets.top)
            }
            .defaultScrollAnchor(anchor)
            .scrollClipDisabled()
        }
        .background(Color.white)
        let frame = CGRect(origin: .zero, size: Self.size)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = frame
        let controller = UIHostingController(rootView: page)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        controller.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let image = UIGraphicsImageRenderer(bounds: frame).image { _ in
            window.drawHierarchy(in: frame, afterScreenUpdates: true)
        }
        return Shot(image: try XCTUnwrap(image.cgImage), inset: controller.view.safeAreaInsets.top)
    }
}
