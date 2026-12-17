// TokenTests.swift
// History levels, the Today fill, the type scale, motion and the grid mark.
import XCTest
import SwiftUI
import UIKit
import SharedKit
@testable import Shipped

final class HistoryLevelTests: XCTestCase {
    func testBoardThresholdsForAGoalOfFive() {
        // The History board: 0, 1–2, 3–4, 5–7 and 8 or more.
        let expected: [Int: HistoryLevel] = [
            0: .empty, 1: .low, 2: .low, 3: .partial, 4: .partial,
            5: .met, 6: .met, 7: .met, 8: .high, 20: .high,
        ]
        for (commits, level) in expected {
            XCTAssertEqual(HistoryLevel(commits: commits, goal: 5), level, "\(commits) commits")
        }
    }

    func testGoalOfOne() {
        XCTAssertEqual(HistoryLevel(commits: 0, goal: 1), .empty)
        XCTAssertEqual(HistoryLevel(commits: 1, goal: 1), .met)
        XCTAssertEqual(HistoryLevel(commits: 2, goal: 1), .high)
    }

    func testNegativeCountsAndGoalsAreSafe() {
        XCTAssertEqual(HistoryLevel(commits: -3, goal: 5), .empty)
        XCTAssertEqual(HistoryLevel(commits: 1, goal: 0), .met)
    }

    func testOnlyMetAndHighMeetTheGoal() {
        XCTAssertEqual(HistoryLevel.allCases.filter(\.isGoalMet), [.met, .high])
    }

    func testLevelsGetMoreOrange() {
        let fractions = HistoryLevel.allCases.map(\.brandFraction)
        XCTAssertEqual(fractions, [0, 0.30, 0.55, 0.80, 1])
    }

    func testEmptyCellIsTheSurfaceAndTheTopLevelIsTheBrand() {
        XCTAssertEqual(HistoryLevel.empty.color, ShippedColor.surface)
        XCTAssertEqual(HistoryLevel.high.color.dark, ShippedColor.brand.dark)
        XCTAssertEqual(HistoryLevel.high.color.light, ShippedColor.brand.light)
    }
}

final class GoalFillTests: XCTestCase {
    func testBoardFormula() {
        XCTAssertEqual(GoalFill.fraction(count: 0, goal: 5), 0.06, accuracy: 1e-9)
        XCTAssertEqual(GoalFill.fraction(count: 3, goal: 5), 0.468, accuracy: 1e-9)
        XCTAssertEqual(GoalFill.fraction(count: 4, goal: 5), 0.624, accuracy: 1e-9)
    }

    func testMeetingTheGoalFillsTheScreen() {
        XCTAssertEqual(GoalFill.fraction(count: 5, goal: 5), 1)
        XCTAssertEqual(GoalFill.fraction(count: 9, goal: 5), 1)
    }

    func testNoGoalCountsAsMet() {
        XCTAssertEqual(GoalFill.fraction(count: 0, goal: 0), 1)
    }

    func testNeverEmptyAndNeverFullBeforeTheGoal() {
        for goal in 1...30 {
            for count in -1..<goal {
                let fraction = GoalFill.fraction(count: count, goal: goal)
                XCTAssertGreaterThanOrEqual(fraction, 0.06)
                XCTAssertLessThanOrEqual(fraction, 0.78)
            }
        }
    }
}

final class TypographyTests: XCTestCase {
    func testEveryStyleIsItsBoardSizeAtTheDefaultTextSize() {
        for style in ShippedTextStyle.all {
            XCTAssertEqual(style.pointSize(at: .large), style.size, accuracy: 0.5, style.name)
        }
    }

    func testEveryStyleScalesUp() {
        for style in ShippedTextStyle.all {
            let largest = style.pointSize(at: .accessibilityExtraExtraExtraLarge)
            XCTAssertGreaterThan(largest, style.size, style.name)
        }
    }

    func testEveryStyleScalesDown() {
        for style in ShippedTextStyle.all {
            XCTAssertLessThan(style.pointSize(at: .extraSmall), style.size, style.name)
        }
    }

    func testDisplaySizesStopAtTheirCap() {
        for style in ShippedTextStyle.all {
            guard let cap = style.maximumSize else { continue }
            XCTAssertLessThanOrEqual(style.pointSize(at: .accessibilityExtraExtraExtraLarge), cap, style.name)
        }
    }

    func testStyleNamesAreUnique() {
        let names = ShippedTextStyle.all.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
    }

    func testASizedStyleChangesOnlyItsSize() {
        for style in ShippedTextStyle.all {
            XCTAssertEqual(style.sized(style.size), style, style.name)
            XCTAssertEqual(style.sized(style.size + 8).size, style.size + 8, style.name)
        }
    }
}

final class MotionTests: XCTestCase {
    func testEveryTokenHasAReduceMotionAnswer() {
        for token in Motion.all {
            XCTAssertNotNil(token.resolved(reduceMotion: false), token.name)
            // nil under Reduce Motion is a choice (change at once), so the
            // test is that the two differ only where movement is involved.
            if ["colorChange", "fade"].contains(token.name) {
                XCTAssertNotNil(token.resolved(reduceMotion: true), token.name)
            }
        }
    }

    func testMovingAnimationsDoNotMoveUnderReduceMotion() {
        for token in [Motion.fill, Motion.press, Motion.select, Motion.grow] {
            XCTAssertNil(token.resolved(reduceMotion: true), token.name)
        }
    }
}

final class GridMarkTests: XCTestCase {
    func testNineCellsInsideTheSquare() {
        let cells = GridMark.cellRects(side: 15)
        XCTAssertEqual(cells.count, 9)
        let bounds = CGRect(x: 0, y: 0, width: 15, height: 15)
        for cell in cells {
            XCTAssertTrue(bounds.contains(cell), "\(cell)")
            XCTAssertEqual(cell.width, 4, accuracy: 1e-9)
        }
        XCTAssertEqual(cells.last?.maxX ?? 0, 15, accuracy: 1e-9)
        XCTAssertEqual(cells.last?.maxY ?? 0, 15, accuracy: 1e-9)
    }

    func testCellsScaleWithTheSide() {
        let cells = GridMark.cellRects(side: 30, origin: CGPoint(x: 10, y: 20))
        XCTAssertEqual(cells.first, CGRect(x: 10, y: 20, width: 8, height: 8))
        XCTAssertEqual(cells.last?.maxX ?? 0, 40, accuracy: 1e-9)
    }

    func testImageSizes() {
        XCTAssertEqual(GridMark.image(side: 15, color: .black).size, CGSize(width: 15, height: 15))
        XCTAssertEqual(GridMark.shieldIcon().size, CGSize(width: 76, height: 76))
    }

    func testFlamePathStaysInItsFrame() {
        let rect = CGRect(x: 0, y: 0, width: 108, height: 128)
        let bounds = Flame().path(in: rect).boundingRect
        XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(bounds), "\(bounds)")
    }
}
