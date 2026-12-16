// DotFieldEngineTests.swift
// The dot field through time: how dots fly between shapes, the Reduce
// Motion cross-fade, the lock's fill, the flame and ripples.
import SwiftUI
import XCTest
@testable import Shipped

final class DotFieldEngineTests: XCTestCase {
    /// An engine whose clock starts at 0, so times here are seconds.
    private func engine() -> DotFieldEngine {
        DotFieldEngine(epoch: 0)
    }

    private func meanDistance(_ a: [RenderedDot], _ b: [RenderedDot]) -> Double {
        let pairs = zip(a, b)
        return pairs.reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } / Double(max(1, min(a.count, b.count)))
    }

    func testReduceMotionPicksTheCrossFade() {
        XCTAssertEqual(DotTransitionStyle(reduceMotion: true), .crossFade)
        XCTAssertEqual(DotTransitionStyle(reduceMotion: false), .fly)
    }

    func testAtRestTheDotsSitOnTheLayout() {
        let field = engine()
        field.show(.symbol(.check), at: 0, style: .fly)
        let layout = field.layout(.symbol(.check))
        let still = field.frame(at: 5, still: true).dots
        XCTAssertEqual(still.count, layout.count)
        for (dot, rest) in zip(still, layout) {
            XCTAssertEqual(dot.x, rest.x, accuracy: 1e-9)
            XCTAssertEqual(dot.y, rest.y, accuracy: 1e-9)
            XCTAssertEqual(dot.r, rest.r, accuracy: 1e-9)
            XCTAssertEqual(dot.alpha, 1)
            XCTAssertEqual(dot.color, .tint)
        }
    }

    func testTheFirstShapeGrowsFromTheCentre() {
        let field = engine()
        field.show(.symbol(.heart), at: 0, style: .fly)
        // At the start every dot is at the centre with no size, so none
        // is drawn.
        XCTAssertTrue(field.frame(at: 0, still: false).dots.isEmpty)
        XCTAssertEqual(field.frame(at: 1, still: false).dots.count, field.layout(.symbol(.heart)).count)
    }

    func testFlyingDotsSwingOutThenLand() {
        let field = engine()
        field.show(.symbol(.heart), at: 0, style: .fly)
        field.show(.symbol(.check), at: 2, style: .fly)
        let landed = field.frame(at: 10, still: true).dots
        let midway = field.frame(at: 2 + 0.365, still: false).dots
        let arrived = field.frame(at: 2 + 0.73, still: false).dots
        XCTAssertGreaterThan(meanDistance(midway, landed), 15, "Midway, the dots are in flight.")
        // Landed, only the tilt and breathing move them, by a few points.
        XCTAssertLessThan(meanDistance(arrived, landed), 4)
    }

    func testMorphPairsEveryDot() {
        let field = engine()
        field.show(.symbol(.check), at: 0, style: .fly)
        let check = field.layout(.symbol(.check)).count
        let video = field.layout(.symbol(.video)).count
        XCTAssertEqual(field.particleCount, check)
        field.show(.symbol(.video), at: 1, style: .fly)
        XCTAssertEqual(field.particleCount, max(check, video))
        // Surplus dots shrink to nothing: landed, only the layout shows.
        XCTAssertEqual(field.frame(at: 3, still: true).dots.count, video)
    }

    func testTheSameLayoutDoesNotMove() {
        let field = engine()
        field.show(.symbol(.lock), at: 0, style: .fly)
        field.show(.lock(fill: 0), at: 2, style: .fly)
        // No new morph: a moment later the dots are where they were.
        let before = field.frame(at: 1.99, still: true).dots
        XCTAssertEqual(meanDistance(field.frame(at: 2.01, still: true).dots, before), 0)
        XCTAssertEqual(field.particleCount, field.layout(.symbol(.lock)).count)
    }

    func testCrossFadeKeepsEveryDotStillAndSplitsTheOpacity() {
        let field = engine()
        field.show(.symbol(.heart), at: 0, style: .crossFade)
        field.show(.symbol(.check), at: 1, style: .crossFade)
        let layers = field.layers(at: 1.15, reduceMotion: true)
        XCTAssertEqual(layers.count, 2)
        XCTAssertEqual(layers[0].opacity + layers[1].opacity, 1, accuracy: 1e-9)
        XCTAssertEqual(layers[1].opacity, 0.5, accuracy: 1e-9)
        // Neither layer moves: the old shape and the new, each at rest.
        let heart = field.layout(.symbol(.heart))
        let check = field.layout(.symbol(.check))
        XCTAssertEqual(layers[0].frame.dots.map(\.x), heart.map(\.x))
        XCTAssertEqual(layers[1].frame.dots.map(\.x), check.map(\.x))
        XCTAssertEqual(layers[1].frame.dots.map(\.y), check.map(\.y))
        // Once faded, one layer.
        let after = field.layers(at: 1.4, reduceMotion: true)
        XCTAssertEqual(after.count, 1)
        XCTAssertEqual(after[0].opacity, 1)
    }

    func testFlyingDrawsOneLayer() {
        let field = engine()
        field.show(.symbol(.heart), at: 0, style: .fly)
        field.show(.symbol(.check), at: 1, style: .fly)
        XCTAssertEqual(field.layers(at: 1.1, reduceMotion: false).count, 1)
    }

    func testLockFillRisesFromTheBottom() {
        let field = engine()
        field.show(.lock(fill: 0), at: 0, style: .fly)
        let locked = field.frame(at: 2, still: true).dots
        XCTAssertLessThan(locked.map(\.alpha).max() ?? 1, 0.6, "Locked: every dot is dim.")

        field.show(.lock(fill: 1.0 / 3), at: 3, style: .fly)
        let layout = field.layout(.symbol(.lock))
        guard let low = layout.firstIndex(where: { $0.y > 60 }),
              let high = layout.firstIndex(where: { $0.y < 0 }) else {
            return XCTFail("The lock has dots above and below its fill line.")
        }
        let start = field.frame(at: 3, still: false).dots
        XCTAssertEqual(start[low].alpha, 0.51, accuracy: 1e-9, "The fill rises over 350 ms.")
        let filled = field.frame(at: 3.4, still: false).dots
        XCTAssertEqual(filled[low].alpha, 1, accuracy: 1e-9)
        XCTAssertEqual(filled[high].alpha, 0.51, accuracy: 1e-9)

        field.show(.lock(fill: 1), at: 4, style: .fly)
        XCTAssertTrue(field.frame(at: 5, still: true).dots.allSatisfy { $0.alpha == 1 }, "Open: every dot is solid.")
    }

    func testTheFlameLightsFromTheBase() {
        let field = engine()
        field.show(.flame(lit: false), at: 0, style: .fly)
        let unlit = field.frame(at: 2, still: false)
        XCTAssertNil(unlit.glow)
        XCTAssertTrue(unlit.dots.allSatisfy { $0.color == .tint && abs($0.alpha - 0.72) < 1e-9 })

        field.show(.flame(lit: true), at: 3, style: .fly)
        // 300 ms in, the base has caught and the tip has not.
        let catching = field.frame(at: 3.3, still: false).dots
        let layout = field.layout(.symbol(.flame))
        let baseLit = zip(catching, layout).filter { $0.1.y > 80 }.allSatisfy { $0.0.color != .tint }
        let tipLit = zip(catching, layout).filter { $0.1.y < -80 }.contains { $0.0.color != .tint }
        XCTAssertTrue(baseLit)
        XCTAssertFalse(tipLit)

        let burning = field.frame(at: 6, still: false)
        XCTAssertNotNil(burning.glow)
        XCTAssertTrue(burning.dots.allSatisfy { $0.color != .tint })
        XCTAssertTrue(burning.embers.isEmpty, "The embers burn out within 1.35 s.")
    }

    func testUnderReduceMotionTheFlameIsLitWithoutAFlash() {
        let field = engine()
        field.show(.flame(lit: false), at: 0, style: .crossFade)
        field.show(.flame(lit: true), at: 1, style: .crossFade)
        let frame = field.frame(at: 1, still: true)
        let layout = field.layout(.symbol(.flame))
        for (dot, rest) in zip(frame.dots, layout) {
            // Each dot at its own heat: no gold flash, no swell.
            XCTAssertEqual(dot.color, .fire(Int((rest.heat + 0.5).rounded(.down))))
            XCTAssertEqual(dot.r, rest.r, accuracy: 1e-9)
        }
        XCTAssertTrue(frame.embers.isEmpty)
    }

    func testRipplesMoveDotsOnlyWithoutReduceMotion() {
        let calm = engine()
        let rippled = engine()
        let still = engine()
        for field in [calm, rippled, still] { field.show(.lock(fill: 0), at: 0, style: .fly) }
        rippled.ripple(.commit(), at: 2, reduceMotion: false)
        still.ripple(.commit(), at: 2, reduceMotion: true)
        let base = calm.frame(at: 2.2, still: false).dots
        XCTAssertGreaterThan(meanDistance(rippled.frame(at: 2.2, still: false).dots, base), 0.1)
        XCTAssertEqual(meanDistance(still.frame(at: 2.2, still: false).dots, base), 0)
    }

    func testATouchNearTheShapeRipples() {
        let field = engine()
        field.show(.symbol(.heart), at: 0, style: .fly)
        XCTAssertTrue(field.touchBegan(at: DotPoint(x: 0, y: 20), now: 1, reduceMotion: false))
        XCTAssertFalse(field.touchBegan(at: DotPoint(x: 0, y: 200), now: 1, reduceMotion: false))
    }

    func testTheGridHoldsStillButPulses() {
        let field = engine()
        field.show(.commitGrid(days: DotLayoutFixtures.paywallDays), at: 0, style: .fly)
        let a = field.frame(at: 2, still: false).dots
        let b = field.frame(at: 2.5, still: false).dots
        XCTAssertEqual(a.map(\.x), b.map(\.x), "No tilt: the grid stays put.")
        XCTAssertNotEqual(a.map(\.alpha), b.map(\.alpha), "The grid pulses.")
        // Under Reduce Motion it holds one opacity.
        XCTAssertEqual(field.frame(at: 2, still: true).dots.first?.alpha ?? 0, 0.19 * 0.88, accuracy: 1e-9)
    }

    /// One frame of the busiest shape, the flame as it lights: the
    /// field's own work in a frame, without drawing. The result is in the
    /// test log.
    func testFrameCost() {
        let field = engine()
        field.show(.flame(lit: false), at: 0, style: .fly)
        field.show(.flame(lit: true), at: 1, style: .fly)
        field.touch = DotPoint(x: 0, y: 0)
        field.ripple(.commit(), at: 1, reduceMotion: false)
        var time = 1.0
        measure {
            for _ in 0..<60 {
                time += 1.0 / 60
                _ = field.layers(at: time, reduceMotion: false)
            }
        }
    }
}

final class DotFieldViewTests: XCTestCase {
    func testDecorativeUnlessLabelledOrANumber() {
        let label = Text(verbatim: "Apps open")
        XCTAssertEqual(DotFieldAccessibility(shape: .symbol(.lock), label: nil), .hidden)
        XCTAssertEqual(DotFieldAccessibility(shape: .flame(lit: true), label: nil), .hidden)
        XCTAssertEqual(DotFieldAccessibility(shape: .symbol(.lock), label: label), .labelled(label))
        XCTAssertEqual(DotFieldAccessibility(shape: .number(12), label: nil), .number(12))
        XCTAssertEqual(DotFieldAccessibility(shape: .number(2), label: label), .labelled(label))
    }

    func testScalesWithItsContainer() {
        XCTAssertEqual(DotFieldGeometry.scale(for: CGSize(width: 390, height: 844), shape: .symbol(.heart)), 1)
        // The smallest iPhone iOS 18 runs on (iPhone SE, 375 points).
        XCTAssertEqual(DotFieldGeometry.scale(for: CGSize(width: 375, height: 400), shape: .symbol(.heart)), 375.0 / 390, accuracy: 1e-9)
        // A short container shrinks the field to fit the shape.
        XCTAssertEqual(DotFieldGeometry.scale(for: CGSize(width: 390, height: 55), shape: .commitGrid(days: [])), 0.5, accuracy: 1e-9)
        XCTAssertEqual(DotFieldGeometry.scale(for: .zero, shape: .number(1)), 0)
    }

    func testTouchesMapToReferencePoints() {
        let size = CGSize(width: 195, height: 200)
        let point = DotFieldGeometry.reference(CGPoint(x: 97.5 + 10, y: 100 - 5), in: size, scale: 0.5)
        XCTAssertEqual(point, DotPoint(x: 20, y: -10))
    }

    func testDotsAreBatchedByColourAndOpacity() {
        let steps = DotFieldRenderer.opacitySteps + 1
        XCTAssertNil(DotFieldRenderer.bucket(color: .tint, alpha: 0))
        XCTAssertNil(DotFieldRenderer.bucket(color: .tint, alpha: 0.01))
        XCTAssertEqual(DotFieldRenderer.bucket(color: .tint, alpha: 1), DotFieldRenderer.opacitySteps)
        XCTAssertEqual(DotFieldRenderer.bucket(color: .fire(8), alpha: 0.5), 9 * steps + 16)
        XCTAssertEqual(DotFieldRenderer.bucket(color: .fire(20), alpha: 1), 9 * steps + 32, "Off the ramp clamps to its end.")
        XCTAssertEqual(DotFieldRenderer.colorCount, 10)
    }
}
