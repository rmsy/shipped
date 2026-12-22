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

    private let instructions = ["hold to use", "keep holding"]

    func testInstructionWrapsAtTheLargestSize() {
        for instruction in instructions {
            let one = height("hold", at: .accessibility5, in: largestInside)
            let two = height(instruction, at: .accessibility5, in: largestInside)
            // Shrunk onto one line, it would be no taller than one word.
            XCTAssertGreaterThan(two, one * 1.8, "\(instruction) should take two full-size lines")
        }
    }

    func testInstructionStaysOnOneLineAtTheDefaultSize() {
        for instruction in instructions {
            XCTAssertEqual(height(instruction, at: .large, in: defaultInside),
                           height("hold", at: .large, in: defaultInside), accuracy: 0.5, instruction)
        }
    }

    func testNumberAndInstructionFitInsideTheRing() {
        for size in DynamicTypeSize.allCases {
            for instruction in instructions {
                let lines = PassRingLines {
                    Text(trackedNumber: "60").shippedFont(.numeral)
                    Text(verbatim: instruction).shippedFont(.footnote)
                }
                .environment(\.dynamicTypeSize, size)
                let scaled = UIFontMetrics(forTextStyle: .largeTitle).scaledValue(
                    for: 210,
                    compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
                )
                let side = min(scaled, 375 - 2 * Spacing.screen) - 2 * (5 + 10 + Spacing.l)
                let fitted = UIHostingController(rootView: lines)
                    .sizeThatFits(in: CGSize(width: side, height: 100_000))
                XCTAssertLessThanOrEqual(fitted.width, side + 0.5, "\(instruction) at \(size)")
                XCTAssertLessThanOrEqual(fitted.height, side + 0.5, "\(instruction) at \(size)")
            }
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

    private func height(_ instruction: String, at size: DynamicTypeSize, in width: CGFloat) -> CGFloat {
        let line = PassRingLines { Text(verbatim: instruction).shippedFont(.footnote) }
            .environment(\.dynamicTypeSize, size)
        return UIHostingController(rootView: line).sizeThatFits(in: CGSize(width: width, height: 100_000)).height
    }
}
