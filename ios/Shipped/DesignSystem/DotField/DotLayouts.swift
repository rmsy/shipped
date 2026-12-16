// DotLayouts.swift
// Where the dots sit for each shape: the prototype's `sculpt` (a silhouette
// filled into a 320-pixel mask, a distance field inside it, and a staggered
// grid of dots sampled from that), its paywall grid and its week bars.
//
// The prototype fills its mask with a canvas; here the mask is filled by a
// scanline over the flattened outline, so a silhouette's layout is the same
// on every device and the tests can pin it. Digits come from the system
// font, as the prototype's do.
import CoreText
import Foundation
import UIKit

enum DotLayouts {
    /// The prototype's phone is 390 points wide; the field draws in that
    /// space and scales it to its container.
    static let referenceWidth: Double = 390
    /// The mask the silhouettes are filled into, in pixels a side.
    static let maskSize = 320
    /// The gap between dots in a row and between rows.
    static let gap = 4.65
    /// The prototype draws its numbers at 340 points.
    static let numberSize: Double = 340

    /// The dots of a layout, sorted as the prototype sorts them: by angle
    /// around the centre, so a change of shape twists, then settles.
    static func dots(for key: DotLayoutKey) -> [Dot] {
        switch key {
        case .symbol(let symbol):
            let polygons = (try? DotPath.polygons(DotPath.silhouette(symbol))) ?? []
            let scale = symbol.size / 100
            let mask = rasterize(
                polygons.map { polygon in
                    polygon.map { point in
                        DotPoint(
                            x: Double(maskSize / 2) + (point.x - 50) * scale,
                            y: Double(maskSize / 2) + (point.y - 50) * scale
                        )
                    }
                },
                rule: .evenOdd
            )
            return sample(distanceField(mask), flame: symbol == .flame)
        case .number(let value):
            let mask = rasterize(numberOutline(String(value)), rule: .nonZero)
            return sample(distanceField(mask), flame: false)
        case .commitGrid(let days):
            return commitGrid(days)
        case .week(let days):
            return week(days)
        }
    }

    // MARK: Mask

    enum FillRule {
        case evenOdd
        case nonZero
    }

    /// Fills polygons, in mask pixels, into a `maskSize`-square mask. A
    /// pixel is in when its centre is: a scanline through each row's
    /// centres, crossing the edges in order.
    static func rasterize(_ polygons: [[DotPoint]], rule: FillRule) -> [Bool] {
        let size = maskSize
        var mask = [Bool](repeating: false, count: size * size)
        struct Edge {
            let x0, y0, x1, y1: Double
        }
        var edges: [Edge] = []
        for polygon in polygons where polygon.count > 1 {
            for k in polygon.indices {
                let a = polygon[k]
                let b = polygon[(k + 1) % polygon.count]
                if a.y != b.y { edges.append(Edge(x0: a.x, y0: a.y, x1: b.x, y1: b.y)) }
            }
        }
        var crossings: [(x: Double, winding: Int)] = []
        for row in 0..<size {
            let y = Double(row) + 0.5
            crossings.removeAll(keepingCapacity: true)
            for edge in edges {
                let down = edge.y0 <= y && y < edge.y1
                let up = edge.y1 <= y && y < edge.y0
                guard down || up else { continue }
                let x = edge.x0 + (y - edge.y0) * (edge.x1 - edge.x0) / (edge.y1 - edge.y0)
                crossings.append((x: x, winding: down ? 1 : -1))
            }
            crossings.sort { $0.x < $1.x }
            var winding = 0
            for k in 0..<max(0, crossings.count - 1) {
                winding += rule == .evenOdd ? (k % 2 == 0 ? 1 : -1) : crossings[k].winding
                guard winding != 0 else { continue }
                let low = max(0, Int((crossings[k].x - 0.5).rounded(.up)))
                let high = min(size, Int((crossings[k + 1].x - 0.5).rounded(.up)))
                if low < high {
                    for column in low..<high { mask[row * size + column] = true }
                }
            }
        }
        return mask
    }

    /// The prototype's inward distance field: 320 inside, 0 outside, then
    /// a forward and a backward chamfer pass (1 along an axis, 1.414 on a
    /// diagonal). The outermost pixels are left as filled.
    static func distanceField(_ mask: [Bool]) -> [Double] {
        let size = maskSize
        var d = mask.map { $0 ? Double(size) : 0 }
        let count = d.count
        var i = size + 1
        while i < count - size - 1 {
            if d[i] != 0 {
                d[i] = min(d[i], d[i - 1] + 1, d[i - size] + 1, d[i - size - 1] + 1.414, d[i - size + 1] + 1.414)
            }
            i += 1
        }
        i = count - size - 2
        while i > size {
            if d[i] != 0 {
                d[i] = min(d[i], d[i + 1] + 1, d[i + size] + 1, d[i + size + 1] + 1.414, d[i + size - 1] + 1.414)
            }
            i -= 1
        }
        return d
    }

    /// The prototype's sampling: a 67 × 67 grid, every other row nudged a
    /// quarter gap, keeping the points inside the shape. Depth comes from
    /// the distance; size from a light falling from the upper left, so the
    /// dots read as a raised form.
    static func sample(_ d: [Double], flame: Bool) -> [Dot] {
        let size = maskSize
        let half = Double(size / 2)
        var dots: [(dot: Dot, angle: Double, index: Int)] = []
        for j in -33...33 {
            for i in -33...33 {
                let x = Double(i) * gap + Double(j % 2) * gap * 0.25
                let v = Double(j) * gap
                let p = size * Int((half + v + 0.5).rounded(.down)) + Int((half + x + 0.5).rounded(.down))
                guard p - 5 * size >= 0, p + 5 * size < d.count, d[p] >= 0.6 else { continue }
                let z = d[p].squareRoot() * 6.8
                let nx = (d[p + 5] - d[p - 5]) * 0.1
                let ny = (d[p + 5 * size] - d[p - 5 * size]) * 0.1
                let light = dotClamp((nx * 0.47 + ny * 0.75) * 0.68 + 0.23) * exp(-d[p] / 32)
                let r = dotClamp(2.34 - 1.56 * light - 0.31 * sin(x * 0.042 + v * 0.019), 0.72, 2.6)
                var dot = Dot(x: x, y: v, z: z, r: r)
                if flame {
                    // Time the wave from the base, with a warmer core
                    // around the inner curl.
                    dot.delay = 2.25 * (132 - v) + 0.007 * x * x + 24 * sin(x * 0.068 + v * 0.026)
                    dot.heat = 2 + 4 * dotClamp(1 - hypot(x, v - 52) / 110) + v * 0.009
                }
                dots.append((dot: dot, angle: atan2(v, x), index: dots.count))
            }
        }
        // Points on one ray from the centre share an angle, but atan2 can
        // differ in its last bit between platforms. Compare angles to a
        // nanoradian, then by sampling order, so the order is the same
        // everywhere.
        func key(_ angle: Double) -> Double { (angle * 1e9).rounded(.down) }
        dots.sort { key($0.angle) != key($1.angle) ? key($0.angle) < key($1.angle) : $0.index < $1.index }
        return dots.map { $0.dot }
    }

    /// A number's outline, in mask pixels: heavy system digits at
    /// `numberSize` points, centred on the mask by advance across and by ink up and
    /// down, and narrowed to 300 points if wider, as the prototype's
    /// `fillText(symbol, 0, …, 300)` does.
    static func numberOutline(_ text: String) -> [[DotPoint]] {
        let uiFont = UIFont.systemFont(ofSize: numberSize, weight: .black)
        let font = uiFont as CTFont
        let attributed = NSAttributedString(string: text, attributes: [.font: uiFont])
        let line = CTLineCreateWithAttributedString(attributed)
        let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
        let path = CGMutablePath()
        let runs = (CTLineGetGlyphRuns(line) as? [CTRun]) ?? []
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            // Digits never fall back to another font, so every run's
            // glyphs are the system font's.
            for (glyph, position) in zip(glyphs, positions) {
                var transform = CGAffineTransform(translationX: position.x, y: position.y)
                if let outline = CTFontCreatePathForGlyph(font, glyph, &transform) {
                    path.addPath(outline)
                }
            }
        }
        let bounds = path.boundingBoxOfPath
        guard !bounds.isNull, advance > 0 else { return [] }
        let squeeze = advance > 300 ? 300 / advance : 1
        let centre = Double(maskSize / 2)
        // The canvas puts the baseline at (ascent − descent) / 2 below the
        // centre, which centres the ink.
        let baseline = centre + Double(bounds.maxY + bounds.minY) / 2
        return flatten(path).map { polygon in
            polygon.map { point in
                DotPoint(x: centre + (point.x - advance / 2) * squeeze, y: baseline - point.y)
            }
        }
    }

    /// A Core Graphics path as polygons, with curves split as `DotPath`
    /// splits them.
    static func flatten(_ path: CGPath) -> [[DotPoint]] {
        var polygons: [[DotPoint]] = []
        var current: [DotPoint] = []
        var point = DotPoint(x: 0, y: 0)
        func finish() {
            if !current.isEmpty { polygons.append(current) }
            current = []
        }
        path.applyWithBlock { element in
            let e = element.pointee
            func at(_ i: Int) -> DotPoint {
                DotPoint(x: Double(e.points[i].x), y: Double(e.points[i].y))
            }
            switch e.type {
            case .moveToPoint:
                finish()
                point = at(0)
                current = [point]
            case .addLineToPoint:
                point = at(0)
                current.append(point)
            case .addQuadCurveToPoint:
                current += DotPath.quad(point, at(0), at(1), steps: DotPath.quadSteps)
                point = at(1)
            case .addCurveToPoint:
                current += DotPath.cubic(point, at(0), at(1), at(2), steps: DotPath.cubicSteps)
                point = at(2)
            case .closeSubpath:
                finish()
            @unknown default:
                break
            }
        }
        finish()
        return polygons
    }

    // MARK: Grids

    /// The paywall's grid (`offerGrid`): 28 columns 12 points apart, 10
    /// rows 10 apart, dots of 4.3. A day's commits light its column from
    /// the bottom; the rest sit at 19%.
    static func commitGrid(_ days: [Int]) -> [Dot] {
        var dots: [Dot] = []
        for i in 0..<28 {
            let commits = i < days.count ? days[i] : 0
            for j in 0..<10 {
                dots.append(Dot(
                    x: -162 + Double(i) * 12,
                    y: -45 + Double(j) * 10,
                    z: 0,
                    r: 4.3,
                    alpha: j >= 10 - commits ? 1 : 0.19
                ))
            }
        }
        return dots
    }

    /// The x of day `index`'s bar, Monday first, from the week row's
    /// layout: seven 44-point buttons spread across 342 points.
    static func weekCenter(_ index: Int) -> Double {
        let spacing = (342.0 - 44) / 6
        return 46 + Double(index) * spacing - referenceWidth / 2
    }

    /// Which days count (`mountWeek`): five columns of dots a day, 6.6
    /// apart. A day that counts stands as a bar of its own height; a day
    /// off folds the same dots into a quiet line, so toggling a day moves
    /// the dots rather than adding or removing them.
    static func week(_ days: [Bool]) -> [Dot] {
        let heights = [5, 8, 11, 7, 10, 8, 5]
        var dots: [Dot] = []
        for (index, height) in heights.enumerated() {
            let on = index < days.count ? days[index] : false
            for x in -2...2 {
                for y in -height...height {
                    if abs(x) == 2, abs(y) == height { continue }
                    dots.append(Dot(
                        x: weekCenter(index) + Double(x) * 6.6,
                        y: Double(y) * (on ? 6.6 : 1),
                        z: 19,
                        r: on ? 2.85 : (y == 0 ? 2.6 : 0),
                        alpha: on ? 1 : 0.4
                    ))
                }
            }
        }
        return dots
    }
}

/// Layouts are pure, so each is sculpted once and shared by every dot
/// field: a screen that mounts its own field does not redo the mask.
final class DotLayoutCache: @unchecked Sendable {
    static let shared = DotLayoutCache()

    private let lock = NSLock()
    private var layouts: [DotLayoutKey: [Dot]] = [:]

    func dots(for key: DotLayoutKey) -> [Dot] {
        lock.lock()
        let cached = layouts[key]
        lock.unlock()
        if let cached { return cached }
        let dots = DotLayouts.dots(for: key)
        lock.lock()
        layouts[key] = dots
        lock.unlock()
        return dots
    }
}

/// The prototype's `clamp`, to 0...1 unless told otherwise.
func dotClamp(_ value: Double, _ low: Double = 0, _ high: Double = 1) -> Double {
    min(high, max(low, value))
}
