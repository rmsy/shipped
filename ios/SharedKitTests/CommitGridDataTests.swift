// CommitGridDataTests.swift
import XCTest
@testable import SharedKit

final class CommitGridDataTests: XCTestCase {
    func testBuildYearDataHas53WeeksOf7Days() {
        let grid = CommitGridData.buildYearData()
        XCTAssertEqual(grid.count, 53)
        for col in grid {
            XCTAssertEqual(col.count, 7)
        }
    }

    func testAllLevelsWithinRange() {
        let grid = CommitGridData.buildYearData()
        for col in grid {
            for lvl in col {
                XCTAssertGreaterThanOrEqual(lvl, 0)
                XCTAssertLessThanOrEqual(lvl, 4)
            }
        }
    }

    func testDeterministicForSameSeed() {
        let a = CommitGridData.buildYearData(seed: 11)
        let b = CommitGridData.buildYearData(seed: 11)
        XCTAssertEqual(a, b, "same seed produces identical grids")
    }

    func testDifferentSeedsProduceDifferentGrids() {
        let a = CommitGridData.buildYearData(seed: 11)
        let b = CommitGridData.buildYearData(seed: 99)
        XCTAssertNotEqual(a, b)
    }

    func testLast20DaysReturnsExactly20Values() {
        let grid = CommitGridData.buildYearData()
        let trail = CommitGridData.last20Days(from: grid)
        XCTAssertEqual(trail.count, 20)
    }

    func testLast20DaysReturnsTailOfFlattenedGrid() {
        let grid = CommitGridData.buildYearData()
        let flat = grid.flatMap { $0 }
        let trail = CommitGridData.last20Days(from: grid)
        XCTAssertEqual(trail, Array(flat.suffix(20)))
    }
}
