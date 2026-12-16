// DotPathTests.swift
// The SVG path parser behind the dot field's silhouettes.
import XCTest
@testable import Shipped

final class DotPathTests: XCTestCase {
    private func points(_ polygon: [DotPoint]) -> [[Double]] {
        polygon.map { [$0.x, $0.y] }
    }

    func testTokensReadCompactNumbers() {
        XCTAssertEqual(
            DotPath.tokens("M1-.5.5e1,2 2E-1"),
            [.command("M"), .number(1), .number(-0.5), .number(5), .number(2), .number(0.2)]
        )
    }

    func testAbsoluteLinesHorizontalsAndVerticals() throws {
        let polygons = try DotPath.polygons("M0 0H10V10H0Z")
        XCTAssertEqual(polygons.count, 1)
        XCTAssertEqual(points(polygons[0]), [[0, 0], [10, 0], [10, 10], [0, 10]])
    }

    func testRelativeCommandsAndImplicitLinetos() throws {
        let relative = try DotPath.polygons("m1 1 2 0v2h-2z")
        XCTAssertEqual(points(relative[0]), [[1, 1], [3, 1], [3, 3], [1, 3]])
        let absolute = try DotPath.polygons("M0 0 10 0 10 10Z")
        XCTAssertEqual(points(absolute[0]), [[0, 0], [10, 0], [10, 10]])
    }

    func testEachMovetoStartsAPolygon() throws {
        let polygons = try DotPath.polygons("M0 0H4V4ZM10 10H14V14Z")
        XCTAssertEqual(polygons.count, 2)
        XCTAssertEqual(polygons[1].first, DotPoint(x: 10, y: 10))
    }

    func testCurvesEndExactlyOnTheirEndPoint() throws {
        let cubic = try DotPath.polygons("M0 0C0 10 10 10 10 0")[0]
        XCTAssertEqual(cubic.count, 1 + DotPath.cubicSteps)
        XCTAssertEqual(cubic.last, DotPoint(x: 10, y: 0))
        // Halfway along this symmetric curve: x 5, y 7.5.
        let middle = cubic[DotPath.cubicSteps / 2]
        XCTAssertEqual(middle.x, 5, accuracy: 1e-9)
        XCTAssertEqual(middle.y, 7.5, accuracy: 1e-9)
    }

    func testSmoothQuadReflectsTheLastControlPoint() throws {
        let polygon = try DotPath.polygons("M0 0Q5 10 10 0T20 0")[0]
        XCTAssertEqual(polygon.count, 1 + 2 * DotPath.quadSteps)
        // The second curve's control point is (15, -10), so its middle is
        // at (15, -5).
        let middle = polygon[DotPath.quadSteps + DotPath.quadSteps / 2]
        XCTAssertEqual(middle.x, 15, accuracy: 1e-9)
        XCTAssertEqual(middle.y, -5, accuracy: 1e-9)
    }

    func testArcFollowsItsCircle() throws {
        // A half circle of radius 5 about (5, 0), swept through negative y.
        let polygon = try DotPath.polygons("M0 0A5 5 0 0 1 10 0")[0]
        XCTAssertGreaterThan(polygon.count, 10)
        XCTAssertEqual(polygon.last, DotPoint(x: 10, y: 0))
        for point in polygon {
            XCTAssertEqual(hypot(point.x - 5, point.y), 5, accuracy: 1e-9)
            XCTAssertLessThanOrEqual(point.y, 1e-9)
        }
    }

    func testArcTooSmallForItsEndsGrows() throws {
        // A radius of 1 cannot span 10 units; SVG scales it up to 5.
        let polygon = try DotPath.polygons("M0 0A1 1 0 0 1 10 0")[0]
        for point in polygon {
            XCTAssertEqual(hypot(point.x - 5, point.y), 5, accuracy: 1e-9)
        }
    }

    func testMalformedDataThrows() {
        XCTAssertThrowsError(try DotPath.polygons("10 10")) { error in
            XCTAssertEqual(error as? DotPathError, .numberBeforeCommand)
        }
        XCTAssertThrowsError(try DotPath.polygons("M0")) { error in
            XCTAssertEqual(error as? DotPathError, .missingNumber)
        }
        XCTAssertThrowsError(try DotPath.polygons("M0 0X1 1")) { error in
            XCTAssertEqual(error as? DotPathError, .unknownCommand("X"))
        }
    }

    func testEverySilhouetteParsesInsideItsBox() throws {
        for symbol in DotSymbol.allCases {
            let polygons = try DotPath.polygons(DotPath.silhouette(symbol))
            XCTAssertFalse(polygons.isEmpty, "\(symbol)")
            for point in polygons.joined() {
                XCTAssert((-5...105).contains(point.x) && (-5...105).contains(point.y), "\(symbol) \(point)")
            }
        }
    }
}
