// HistoryCellTests.swift
// HistoryCell's marks clear 3:1 on every shade in every appearance, and
// the goal-met mark follows the day, not its shade, when the day is given.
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

    func testGoalMetFollowsTheShadeOnlyWhenNotGiven() {
        XCTAssertTrue(HistoryCell(level: .met).isGoalMet)
        XCTAssertFalse(HistoryCell(level: .partial).isGoalMet)
        XCTAssertFalse(HistoryCell(level: nil).isGoalMet)
        XCTAssertFalse(HistoryCell(level: .high, isGoalMet: false, kind: .dayOff).isGoalMet)
    }
}
