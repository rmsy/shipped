// BigNumberScreenTests.swift
// Each screen's big number, as the screen sets it, keeps its last digit
// whole at the largest text size: its ink stops short of the text's right
// edge. A plain `Text` in a numeral style reaches past that edge, and the
// edge of its last digit is cut off (see `TrackedNumberTests`).
import XCTest
import SwiftUI
import UIKit
@testable import Shipped

@MainActor
final class BigNumberScreenTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private let values = [0, 1, 7, 10, 38, 1_470]

    func testAfterTheGoalsStreakIsWhole() throws {
        try assertWhole("After the goal's streak") { StreakPageView.number($0, locale: $1) }
    }

    func testAfterTheGoalsWeekTotalIsWhole() throws {
        try assertWhole("After the goal's week total") { WeekPageView.total($0, locale: $1) }
    }

    func testTheRecapsCountIsWhole() throws {
        try assertWhole("the recap's count") { CountUp.number($0, locale: $1) }
    }

    func testHistorysCountIsWhole() throws {
        try assertWhole("History's count") { HistoryDayHeader.count($0, locale: $1) }
    }

    func testTheEndedStreakIsWhole() throws {
        try assertWhole("Streak ended's number") { StreakEndedPage.number($0, locale: $1) }
    }

    private func assertWhole<V: View>(_ name: String, file: StaticString = #filePath, line: UInt = #line,
                                      _ number: (Int, Locale) -> V) throws {
        for value in values {
            let gap = try trailingGap(number(value, locale), file: file, line: line)
            XCTAssertGreaterThan(gap, 0, "\(name) cut off \(value)", file: file, line: line)
        }
    }

    /// How many points of empty space `view` leaves at its right edge, drawn
    /// at the largest text size: 0 when ink reaches the edge (it was cut
    /// off, or runs past it).
    /// The same measure as `TrackedNumberTests`; keep the two in step.
    private func trailingGap<V: View>(_ view: V, file: StaticString, line: UInt) throws -> Int {
        let renderer = ImageRenderer(content: view
            .foregroundStyle(.black)
            .environment(\.dynamicTypeSize, .accessibility5))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage, "nothing rendered", file: file, line: line)
        let width = image.width, height = image.height
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), file: file, line: line)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(context.data, file: file, line: line).assumingMemoryBound(to: UInt8.self)
        let lastInk = try XCTUnwrap((0..<width).reversed().first { x in
            (0..<height).contains { y in pixels[(y * width + x) * 4 + 3] > 0 }
        }, "no ink", file: file, line: line)
        return width - 1 - lastInk
    }
}
