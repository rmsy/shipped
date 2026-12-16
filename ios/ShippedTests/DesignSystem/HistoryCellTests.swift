// HistoryCellTests.swift
// HistoryCell's marks clear 3:1 on every shade in every appearance, and
// stay lines on the year art's small cells.
import XCTest
import SharedKit
@testable import Shipped

final class HistoryCellTests: XCTestCase {
    func testMarksClearThreeToOneOnEveryShade() {
        let appearances: [(name: String, dark: Bool, increased: Bool)] = [
            ("light", false, false),
            ("dark", true, false),
            ("light, Increase Contrast", false, true),
            ("dark, Increase Contrast", true, true),
        ]
        for level in HistoryLevel.allCases {
            for appearance in appearances {
                let ink = HistoryCell.ink(on: level).resolve(dark: appearance.dark, increasedContrast: appearance.increased)
                let fill = level.color.resolve(dark: appearance.dark, increasedContrast: appearance.increased)
                let ratio = RGBA.contrast(ink, on: fill)
                XCTAssertGreaterThanOrEqual(ratio, 3, "marks on \(level), \(appearance.name): \(ratio)")
            }
        }
    }

    func testMarksStayLinesOnSmallCells() {
        // History's cells keep the full line.
        XCTAssertEqual(HistoryCell.markLine(length: Size.historyDayOffBar), Size.historyMarkLine)
        // The year art's cells, about 6 points: a bar 4 times as long as it
        // is thick.
        let scale: CGFloat = 6 / Size.historyCell
        for length in [Size.historyDayOffBar, Size.historyLapsedSlash] {
            XCTAssertEqual(HistoryCell.markLine(length: length * scale), length * scale / 4, accuracy: 0.001)
        }
    }
}
