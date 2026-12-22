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
    func testLinesWrapAtTheLargestSize() {
        let one = height(line("hold"), at: .accessibility5)
        // Shrunk onto one line, they would be no taller than one word.
        XCTAssertGreaterThan(height(line("Tuesday 3:12 PM"), at: .accessibility5), one * 1.8)
        XCTAssertGreaterThan(height(PassInstruction(isHolding: true), at: .accessibility5), one * 1.8)
    }

    func testLinesStayOnOneLineAtTheDefaultSize() {
        let one = height(line("hold"), at: .large)
        XCTAssertEqual(height(line("Tuesday 3:12 PM"), at: .large), one, accuracy: 0.5)
        XCTAssertEqual(height(PassInstruction(isHolding: true), at: .large), one, accuracy: 0.5)
    }

    func testTheInstructionKeepsItsHeightWhenHeld() {
        for size in DynamicTypeSize.allCases {
            XCTAssertEqual(height(PassInstruction(isHolding: false), at: size),
                           height(PassInstruction(isHolding: true), at: size), accuracy: 0.5, "\(size)")
        }
    }

    func testNumberAndInstructionFitInsideTheRing() {
        for size in DynamicTypeSize.allCases {
            let lines = Group {
                Text(trackedNumber: "60").shippedFont(.numeral)
                PassInstruction(isHolding: true)
            }
            XCTAssertLessThanOrEqual(height(lines, at: size), inside(at: size) + 0.5, "\(size)")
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

    /// The side of the square the ring leaves its lines on the narrowest
    /// iPhone v1 runs on (375 points): 210 points, grown with the text up to
    /// the screen's margins, less the ring's own line and padding.
    private func inside(at size: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        let side = UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: 210, compatibleWith: traits)
        return min(side, 375 - 2 * Spacing.screen) - 2 * (5 + 10 + Spacing.l)
    }

    /// The height the lines take inside the ring.
    private func height<Lines: View>(_ lines: Lines, at size: DynamicTypeSize) -> CGFloat {
        let root = PassRingLines { lines }.environment(\.dynamicTypeSize, size)
        return UIHostingController(rootView: root)
            .sizeThatFits(in: CGSize(width: inside(at: size), height: 100_000)).height
    }
}
