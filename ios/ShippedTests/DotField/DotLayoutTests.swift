// DotLayoutTests.swift
// Where the dots sit: each shape's layout is pinned (positions, not
// pixels), and the parts that build it are checked on their own.
import XCTest
@testable import Shipped

final class DotLayoutTests: XCTestCase {
    func testEveryLayoutMatchesItsFixture() {
        for (key, fixture) in DotLayoutFixtures.all {
            let dots = DotLayouts.dots(for: key)
            let message = "\(key) changed. If on purpose, record:\n\(Self.record(key, dots))"
            XCTAssertEqual(dots.count, fixture.count, message)
            guard dots.count == fixture.count else { continue }
            XCTAssertEqual(dots.reduce(0) { $0 + $1.x }, fixture.sumX, accuracy: 1e-6, message)
            XCTAssertEqual(dots.reduce(0) { $0 + $1.y }, fixture.sumY, accuracy: 1e-6, message)
            XCTAssertEqual(dots.reduce(0) { $0 + $1.z }, fixture.sumZ, accuracy: 1e-6, message)
            XCTAssertEqual(dots.reduce(0) { $0 + $1.r }, fixture.sumR, accuracy: 1e-6, message)
            for (index, x, y, z, r) in fixture.samples {
                let dot = dots[index]
                XCTAssertEqual(dot.x, x, accuracy: 1e-9, "\(key) dot \(index)")
                XCTAssertEqual(dot.y, y, accuracy: 1e-9, "\(key) dot \(index)")
                XCTAssertEqual(dot.z, z, accuracy: 1e-9, "\(key) dot \(index)")
                XCTAssertEqual(dot.r, r, accuracy: 1e-9, "\(key) dot \(index)")
            }
        }
    }

    func testEverySilhouetteHasAFixture() {
        for symbol in DotSymbol.allCases {
            XCTAssertNotNil(DotLayoutFixtures.all[.symbol(symbol)], "\(symbol)")
        }
    }

    func testNumbersAreDrawnInDots() {
        let two = DotLayouts.dots(for: .number(2))
        XCTAssertGreaterThan(two.count, 500)
        XCTAssertEqual(two, DotLayouts.dots(for: .number(2)), "A number's layout is the same each time.")
        for dot in two {
            XCTAssertLessThanOrEqual(abs(dot.x), 160)
            XCTAssertLessThanOrEqual(abs(dot.y), 160)
        }
        // The ink is centred up and down.
        let ys = two.map(\.y)
        XCTAssertEqual((ys.max() ?? 0) + (ys.min() ?? 0), 0, accuracy: 3 * DotLayouts.gap)
    }

    func testTwoDigitsAreWiderThanOne() {
        func width(_ dots: [Dot]) -> Double {
            let xs = dots.map(\.x)
            return (xs.max() ?? 0) - (xs.min() ?? 0)
        }
        let one = DotLayouts.dots(for: .number(1))
        let fifteen = DotLayouts.dots(for: .number(15))
        XCTAssertGreaterThan(fifteen.count, one.count)
        XCTAssertGreaterThan(width(fifteen), width(one))
        // Narrowed to 300 points at most, as the prototype's canvas does.
        XCTAssertLessThanOrEqual(width(DotLayouts.dots(for: .number(888))), 300 + DotLayouts.gap)
    }

    func testDotsAreSortedByAngle() {
        // To a nanoradian: dots on one ray share an angle, and keep their
        // sampling order.
        let angles = DotLayouts.dots(for: .symbol(.heart)).map { (atan2($0.y, $0.x) * 1e9).rounded(.down) }
        XCTAssertEqual(angles, angles.sorted())
    }

    func testEvenOddLeavesAHoleAndNonZeroFillsIt() {
        let outer = [DotPoint(x: 10, y: 10), DotPoint(x: 110, y: 10), DotPoint(x: 110, y: 110), DotPoint(x: 10, y: 110)]
        let inner = [DotPoint(x: 40, y: 40), DotPoint(x: 80, y: 40), DotPoint(x: 80, y: 80), DotPoint(x: 40, y: 80)]
        let size = DotLayouts.maskSize
        let evenOdd = DotLayouts.rasterize([outer, inner], rule: .evenOdd)
        let nonZero = DotLayouts.rasterize([outer, inner], rule: .nonZero)
        XCTAssertTrue(evenOdd[20 * size + 20])
        XCTAssertFalse(evenOdd[60 * size + 60])
        XCTAssertTrue(nonZero[60 * size + 60])
        XCTAssertFalse(evenOdd[5 * size + 5])
        // A pixel is in when its centre is: 100 × 100 less the 40 × 40 hole.
        XCTAssertEqual(evenOdd.filter { $0 }.count, 100 * 100 - 40 * 40)
    }

    func testDistanceGrowsTowardsTheMiddle() {
        let square = [DotPoint(x: 100, y: 100), DotPoint(x: 220, y: 100), DotPoint(x: 220, y: 220), DotPoint(x: 100, y: 220)]
        let size = DotLayouts.maskSize
        let d = DotLayouts.distanceField(DotLayouts.rasterize([square], rule: .evenOdd))
        XCTAssertEqual(d[50 * size + 50], 0)
        XCTAssertEqual(d[100 * size + 100], 1)
        XCTAssertGreaterThan(d[160 * size + 160], d[110 * size + 160])
        XCTAssertEqual(d[160 * size + 160], 60, accuracy: 1)
    }

    func testFlameDotsCarryTheirLightingWave() {
        let flame = DotLayouts.dots(for: .symbol(.flame))
        XCTAssertTrue(flame.allSatisfy { $0.heat > 0.5 && $0.heat < 8 })
        // The base catches before the tip.
        let base = flame.filter { $0.y > 80 }.map(\.delay)
        let tip = flame.filter { $0.y < -80 }.map(\.delay)
        XCTAssertLessThan(base.max() ?? 0, tip.min() ?? 0)
        XCTAssertTrue(DotLayouts.dots(for: .symbol(.lock)).allSatisfy { $0.delay == 0 && $0.heat == 0 })
    }

    func testCommitGridLightsEachDayFromTheBottom() {
        let days = [0, 4, 11] + Array(repeating: 0, count: 25)
        let grid = DotLayouts.commitGrid(days)
        XCTAssertEqual(grid.count, 280)
        func column(_ day: Int) -> [Double] { Array(grid[(day * 10)..<(day * 10 + 10)]).map(\.alpha) }
        XCTAssertEqual(column(0), Array(repeating: 0.19, count: 10))
        XCTAssertEqual(column(1), Array(repeating: 0.19, count: 6) + Array(repeating: 1, count: 4))
        XCTAssertEqual(column(2), Array(repeating: 1, count: 10))
        // Fewer than 28 days leaves the rest empty.
        XCTAssertEqual(DotLayouts.commitGrid([3]).filter { $0.alpha == 1 }.count, 3)
    }

    func testWeekKeepsItsDotsWhenADayToggles() {
        let weekdays = DotLayouts.week([true, true, true, true, true, false, false])
        let everyDay = DotLayouts.week(Array(repeating: true, count: 7))
        XCTAssertEqual(weekdays.count, everyDay.count)
        // A day off is a line: only its middle row shows.
        let saturday = weekdays.filter { abs($0.x - DotLayouts.weekCenter(5)) < 14 }
        XCTAssertTrue(saturday.filter { $0.y != 0 }.allSatisfy { $0.r == 0 })
        XCTAssertEqual(DotLayouts.weekCenter(0), -149)
        XCTAssertEqual(DotLayouts.weekCenter(6), 149, accuracy: 1e-9)
    }

    /// A fixture entry for `key`, ready to paste into DotLayoutFixtures.
    private static func record(_ key: DotLayoutKey, _ dots: [Dot]) -> String {
        let samples = stride(from: 0, to: dots.count, by: 97).map { i in
            "(\(i), \(dots[i].x), \(dots[i].y), \(dots[i].z), \(dots[i].r)),"
        }
        return """
        Fixture(count: \(dots.count), sumX: \(dots.reduce(0) { $0 + $1.x }), \
        sumY: \(dots.reduce(0) { $0 + $1.y }), sumZ: \(dots.reduce(0) { $0 + $1.z }), \
        sumR: \(dots.reduce(0) { $0 + $1.r }), samples: [\(samples.joined(separator: " "))])
        """
    }
}
