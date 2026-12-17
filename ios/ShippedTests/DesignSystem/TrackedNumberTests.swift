// TrackedNumberTests.swift
// The numeral styles track their digits tightly, and tracking also follows
// the last glyph, so a plain `Text` comes out narrower than its ink and the
// last digit is cut off. `Text(trackedNumber:)` leaves the last digit
// untracked. These tests render numbers at the largest text size and check
// that the ink stops short of the text's right edge.
import XCTest
import SwiftUI
import UIKit
@testable import Shipped

@MainActor
final class TrackedNumberTests: XCTestCase {
    private let numeralStyles: [ShippedTextStyle] = [.display, .numeral, .stat]
    private let digits = (0...9).map(String.init)

    // MARK: - Helpers

    /// How many points of empty space `view` leaves at its right edge, drawn
    /// at the largest text size: 0 when ink reaches the edge (it was cut
    /// off, or runs past it).
    private func trailingGap<V: View>(_ view: V, file: StaticString = #filePath,
                                      line: UInt = #line) throws -> Int {
        let renderer = ImageRenderer(content: view
            .foregroundStyle(.black)
            .environment(\.dynamicTypeSize, .accessibility5))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage, "nothing rendered", file: file, line: line)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(drawn, "couldn't read the pixels", file: file, line: line)
        let inkColumns = (0..<width).filter { x in
            (0..<height).contains { y in pixels[(y * width + x) * 4 + 3] > 0 }
        }
        let lastInk = try XCTUnwrap(inkColumns.last, "no ink", file: file, line: line)
        return width - 1 - lastInk
    }

    // MARK: - Tests

    /// The case the fix is for: plainly set, a digit at `display`'s largest
    /// size (190 points, tracked by -13) reaches past its frame. If this
    /// fails, the check below no longer shows anything.
    func testAPlainTrackedDigitLosesItsEdge() throws {
        let gap = try trailingGap(Text(verbatim: "0").shippedFont(.display).lineLimit(1))
        XCTAssertEqual(gap, 0, "a plain tracked digit should reach the edge")
    }

    func testEveryDigitIsWholeInEveryNumeralStyle() throws {
        for style in numeralStyles {
            for digit in digits {
                let gap = try trailingGap(Text(trackedNumber: digit).shippedFont(style).lineLimit(1))
                XCTAssertGreaterThan(gap, 0, "\(style.name) cut off \(digit)")
            }
        }
    }

    func testLongerNumbersAreWhole() throws {
        for style in numeralStyles {
            for number in ["10", "4.2", "1,470"] {
                let gap = try trailingGap(Text(trackedNumber: number).shippedFont(style).lineLimit(1))
                XCTAssertGreaterThan(gap, 0, "\(style.name) cut off \(number)")
            }
        }
    }

    func testTheDigitsBeforeTheLastStayTracked() {
        // Only the last digit loses its tracking: "10" is as wide as "1"
        // tracked plus "0" untracked.
        let style = ShippedTextStyle.stat
        let font = style.uiFont(at: .accessibilityExtraExtraExtraLarge)
        let tracking = style.tracking(at: font.pointSize)
        func width(_ string: String, kern: CGFloat) -> CGFloat {
            (string as NSString).size(withAttributes: [.font: font, .kern: kern]).width
        }
        let expected = width("1", kern: tracking) + width("0", kern: 0)
        let host = UIHostingController(rootView: Text(trackedNumber: "10").shippedFont(style)
            .environment(\.dynamicTypeSize, .accessibility5))
        let size = host.sizeThatFits(in: CGSize(width: 1_000, height: 1_000))
        XCTAssertEqual(size.width, expected, accuracy: 1)
    }

    func testAWholeNumberIsWrittenForTheLocale() {
        func width(_ text: Text) -> CGFloat {
            UIHostingController(rootView: text.shippedFont(.numeral))
                .sizeThatFits(in: CGSize(width: 1_000, height: 1_000)).width
        }
        let formatted = width(Text(trackedNumber: 1_470, locale: Locale(identifier: "en_US")))
        XCTAssertEqual(formatted, width(Text(trackedNumber: "1,470")), accuracy: 0.5)
        XCTAssertGreaterThan(formatted, width(Text(trackedNumber: "1470")) + 1, "no group separator")
    }
}
