// BigNumberScreenTests.swift
// Each screen's big number, as the screen sets it, keeps its last digit
// whole at the largest text size: its ink stops short of the text's right
// edge. A plain `Text` in a numeral style reaches past that edge, and the
// edge of its last digit is cut off (see `TrackedNumberTests`). Settings'
// "5 days a week" too, whose last glyph is a letter.
import XCTest
import SwiftUI
import UIKit
@testable import Shipped

@MainActor
final class BigNumberScreenTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private let values = [0, 1, 7, 10, 38, 1_470]
    /// The narrowest iPhone v1 runs on (iPhone SE, 375 points) less the
    /// screen margins, as in `LargestTextLayoutTests`.
    private let narrowWidth: CGFloat = 375 - 2 * Spacing.screen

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

    func testSettingsGoalIsWhole() throws {
        try assertWhole("Settings' goal", [5, 100]) { SettingsGoalPage.number($0, locale: locale) }
    }

    func testSettingsDayEndIsWhole() throws {
        try assertWhole("Settings' day end", ["4:00 AM", "23:30"]) { SettingsDayEndPage.chosen($0) }
    }

    /// "5 days a week" ends in a letter, not a digit, and wraps on the
    /// narrowest phone at the largest size, so it's drawn at that width. A
    /// heavy "k" reaches a pixel past its own width even with no tracking,
    /// as anywhere in the app; the style's tracking after it added 4 or 5
    /// more, measured on an iPhone simulator.
    func testSettingsDaysAWeekIsWhole() throws {
        try assertWhole("Settings' days a week", [1, 5], proposedWidth: narrowWidth, minimumGap: -2) {
            SettingsDaysPage.count($0)
        }
    }

    private func assertWhole<V: View>(_ name: String, file: StaticString = #filePath, line: UInt = #line,
                                      _ number: (Int, Locale) -> V) throws {
        try assertWhole(name, values, file: file, line: line) { number($0, locale) }
    }

    private func assertWhole<T, V: View>(_ name: String, _ inputs: [T], proposedWidth: CGFloat? = nil,
                                         minimumGap: Int = 1,
                                         file: StaticString = #filePath, line: UInt = #line,
                                         _ make: (T) -> V) throws {
        for input in inputs {
            let gap = try trailingGap(make(input), proposedWidth: proposedWidth, file: file, line: line)
            XCTAssertGreaterThanOrEqual(gap, minimumGap, "\(name) cut off \(input)", file: file, line: line)
        }
    }

    /// How many points of empty space `view` leaves at its right edge, drawn
    /// at the largest text size: 0 when ink reaches the edge, less than 0
    /// when it runs past it (where it would be cut off). Given a width, it's
    /// drawn no wider, and wraps.
    /// The same measure as `TrackedNumberTests`, which needs no width and
    /// counts ink past the edge as 0; keep the two in step.
    private func trailingGap<V: View>(_ view: V, proposedWidth: CGFloat? = nil,
                                      file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        // Room after the view, so ink past its edge is drawn and counted.
        let margin = 40
        let renderer = ImageRenderer(content: view
            .padding(.trailing, CGFloat(margin))
            .foregroundStyle(.black)
            .environment(\.dynamicTypeSize, .accessibility5))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: proposedWidth.map { $0 + CGFloat(margin) }, height: nil)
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
        return width - margin - 1 - lastInk
    }
}
