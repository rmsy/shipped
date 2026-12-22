// PassRingTests.swift
// The lines inside the pass's ring wrap between words at large text sizes,
// and stay on one line at the default size.
import XCTest
import SwiftUI
import UIKit
import SharedKit
@testable import Shipped

@MainActor
final class PassRingTests: XCTestCase {
    /// The square inside the ring on the narrowest iPhone v1 runs on
    /// (375 points), where the ring is as wide as the screen's margins let
    /// it be: less the ring's own line and padding.
    private let largestInside: CGFloat = 375 - 2 * Spacing.screen - 2 * (5 + 10 + Spacing.l)
    /// The same inside the 210-point ring of the default text size.
    private let defaultInside: CGFloat = 210 - 2 * (5 + 10 + Spacing.l)

    func testLinesWrapAtTheLargestSize() {
        let one = height(line("hold"), at: .accessibility5, in: largestInside)
        // Shrunk onto one line, they would be no taller than one word.
        XCTAssertGreaterThan(height(line("Tuesday 3:12 PM"), at: .accessibility5, in: largestInside), one * 1.8)
        XCTAssertGreaterThan(height(PassInstruction(isHolding: true), at: .accessibility5, in: largestInside), one * 1.8)
    }

    func testLinesStayOnOneLineAtTheDefaultSize() {
        let one = height(line("hold"), at: .large, in: defaultInside)
        XCTAssertEqual(height(line("Tuesday 3:12 PM"), at: .large, in: defaultInside), one, accuracy: 0.5)
        XCTAssertEqual(height(PassInstruction(isHolding: true), at: .large, in: defaultInside), one, accuracy: 0.5)
    }

    func testTheInstructionKeepsItsHeightWhenHeld() {
        for size in DynamicTypeSize.allCases {
            XCTAssertEqual(height(PassInstruction(isHolding: false), at: size, in: largestInside),
                           height(PassInstruction(isHolding: true), at: size, in: largestInside), accuracy: 0.5, "\(size)")
        }
    }

    func testNumberAndInstructionFitInsideTheRing() {
        for size in DynamicTypeSize.allCases {
            let scaled = UIFontMetrics(forTextStyle: .largeTitle).scaledValue(
                for: 210,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            )
            let side = min(scaled, 375 - 2 * Spacing.screen) - 2 * (5 + 10 + Spacing.l)
            let lines = Group {
                Text(trackedNumber: "60").shippedFont(.numeral)
                PassInstruction(isHolding: true)
            }
            XCTAssertLessThanOrEqual(height(lines, at: size, in: side), side + 0.5, "\(size)")
        }
    }

    func testALineNeverShrinksBelowTheSmallestStyle() {
        for size in DynamicTypeSize.allCases {
            let category = UIContentSizeCategory(size)
            let smallest = ShippedTextStyle.all.map { $0.pointSize(at: category) }.min() ?? 0
            let shrunk = ShippedTextStyle.footnote.pointSize(at: category) * PassRingLines<Text>.minimumScale(at: size)
            XCTAssertGreaterThan(smallest, 0)
            XCTAssertGreaterThanOrEqual(shrunk, smallest - 0.01, "\(size)")
        }
    }

    private func line(_ string: String) -> some View {
        Text(verbatim: string).shippedFont(.footnote)
    }

    /// The height the ring's lines take inside a ring `width` wide.
    private func height<Lines: View>(_ lines: Lines, at size: DynamicTypeSize, in width: CGFloat) -> CGFloat {
        let root = PassRingLines { lines }.environment(\.dynamicTypeSize, size)
        return UIHostingController(rootView: root).sizeThatFits(in: CGSize(width: width, height: 100_000)).height
    }
}
