// DotPath.swift
// The prototype's silhouettes as SVG path data, and a small parser that
// turns path data into straight-edged polygons for the dot sculptor. Pure:
// no UIKit, so the same polygons come out on every device.
import Foundation

struct DotPoint: Equatable {
    var x: Double
    var y: Double
}

enum DotPathError: Error, Equatable {
    case numberBeforeCommand
    case missingNumber
    case unknownCommand(Character)
}

enum DotPath {
    /// Straight segments per curve. Fixed, not adaptive, so a layout never
    /// depends on the size it is drawn at. At the largest size (276 points
    /// in a 320-pixel mask) the flattened outline strays well under a
    /// pixel from the curve.
    static let cubicSteps = 24
    static let quadSteps = 16
    static let arcStep = Double.pi / 24

    /// The prototype's `silhouettes`, verbatim, in a 100-unit box. Filled
    /// even-odd.
    static func silhouette(_ symbol: DotSymbol) -> String {
        switch symbol {
        case .flame:
            return "M39 2C57 11 70 27 67 46C73 43 77 37 78 33C85 42 88 51 88 61C88 82 72 97 50 97C28 97 12 82 12 61C12 46 23 36 26 24C31 33 26 42 33 48C44 35 46 19 39 2ZM50 87C62 87 67 79 65 70C64 63 58 56 53 52C54 62 39 65 36 73C33 81 41 87 50 87Z"
        case .bell:
            return "M43 12a7 7 0 0 1 14 0v3Q77 20 78 46Q78 62 87 71Q91 79 82 79H18Q9 79 13 71Q22 62 22 46Q23 20 43 15ZM39 85H61A11 11 0 0 1 39 85Z"
        case .heart:
            return "M50 91 C44 88 3 61 3 32 C3 6 34 -1 50 21 C66 -1 97 6 97 32 C97 61 56 88 50 91Z"
        case .video:
            return "M18 13Q4 14 4 29V71Q4 87 20 87H80Q96 87 96 71V29Q96 13 80 13ZM41 31V69L71 50Z"
        case .chat:
            return "M4 44C4 -5 96 -5 96 44Q96 81 46 82L19 96L23 75Q4 66 4 44ZM23 45a6 6 0 1 0 12 0a6 6 0 1 0 -12 0 M44 45a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M65 45a6 6 0 1 0 12 0a6 6 0 1 0 -12 0"
        case .game:
            return "M4 63L10 34Q15 13 31 16Q50 23 69 16Q85 13 90 34L96 63Q100 88 84 86Q79 86 64 70H36Q21 86 16 86Q0 88 4 63ZM25 31V40H16V48H25V57H33V48H42V40H33V31ZM61 49a5 5 0 1 0 10 0a5 5 0 1 0 -10 0 M73 37a5 5 0 1 0 10 0a5 5 0 1 0 -10 0"
        case .lock:
            return "M25 42V28a25 25 0 0 1 50 0V42Q87 42 87 54V85Q87 97 75 97H25Q13 97 13 85V54Q13 42 25 42ZM36 42H64V28a14 14 0 0 0 -28 0ZM46 70V79H54V70a8 8 0 1 0 -8 0Z"
        case .check:
            return "M6 57Q-1 50 6 43T20 43L38 61L80 16Q87 9 94 16T94 30L45 83Q38 90 31 83Z"
        case .apps:
            return "M4 13Q4 4 13 4H36Q45 4 45 13V36Q45 45 36 45H13Q4 45 4 36ZM55 13Q55 4 64 4H87Q96 4 96 13V36Q96 45 87 45H64Q55 45 55 36ZM4 64Q4 55 13 55H36Q45 55 45 64V87Q45 96 36 96H13Q4 96 4 87ZM69 55H81V69H95V81H81V95H69V81H55V69H69Z"
        case .commit:
            return "M2 44H20a31 31 0 0 1 60 0H98V56H80a31 31 0 0 1 -60 0H2ZM32 50a18 18 0 1 0 36 0a18 18 0 1 0 -36 0"
        }
    }

    enum Token: Equatable {
        case command(Character)
        case number(Double)
    }

    /// Splits path data into commands and numbers. Handles the compact
    /// forms SVG allows: "-.5", "1.5.5" (two numbers) and "2e-3".
    static func tokens(_ data: String) -> [Token] {
        let chars = Array(data)
        var tokens: [Token] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isLetter, c != "e", c != "E" {
                tokens.append(.command(c))
                i += 1
            } else if c == " " || c == "," || c == "\t" || c == "\n" || c == "\r" {
                i += 1
            } else {
                var j = i
                if chars[j] == "+" || chars[j] == "-" { j += 1 }
                var seenDot = false
                while j < chars.count, chars[j].isASCII, chars[j].isNumber || (chars[j] == "." && !seenDot) {
                    if chars[j] == "." { seenDot = true }
                    j += 1
                }
                if j < chars.count, chars[j] == "e" || chars[j] == "E" {
                    var k = j + 1
                    if k < chars.count, chars[k] == "+" || chars[k] == "-" { k += 1 }
                    if k < chars.count, chars[k].isASCII, chars[k].isNumber {
                        j = k
                        while j < chars.count, chars[j].isASCII, chars[j].isNumber { j += 1 }
                    }
                }
                if j == i {
                    // A character that is neither: skip it rather than loop.
                    i += 1
                    continue
                }
                if let value = Double(String(chars[i..<j])) {
                    tokens.append(.number(value))
                }
                i = j
            }
        }
        return tokens
    }

    /// Path data as closed polygons, one per subpath, in the path's own
    /// units. Supports M L H V C Q T A Z, absolute and relative.
    static func polygons(_ data: String) throws -> [[DotPoint]] {
        let tokens = Self.tokens(data)
        var polygons: [[DotPoint]] = []
        var current: [DotPoint]?
        var point = DotPoint(x: 0, y: 0)
        var start = point
        var lastControl: DotPoint?
        var command: Character?
        var index = 0

        func number() throws -> Double {
            guard index < tokens.count, case .number(let value) = tokens[index] else {
                throw DotPathError.missingNumber
            }
            index += 1
            return value
        }
        func finish() {
            if let polygon = current, !polygon.isEmpty { polygons.append(polygon) }
            current = nil
        }

        while index < tokens.count {
            if case .command(let c) = tokens[index] {
                command = c
                index += 1
                if c == "Z" || c == "z" {
                    finish()
                    point = start
                    lastControl = nil
                    continue
                }
            }
            guard let cmd = command else { throw DotPathError.numberBeforeCommand }
            let relative = cmd.isLowercase
            let base = relative ? point : DotPoint(x: 0, y: 0)
            func next() throws -> DotPoint {
                let x = try number()
                let y = try number()
                return DotPoint(x: base.x + x, y: base.y + y)
            }

            switch cmd.uppercased() {
            case "M":
                finish()
                point = try next()
                start = point
                current = [point]
                lastControl = nil
                // Numbers after a moveto are linetos.
                command = relative ? "l" : "L"
                continue
            default:
                break
            }

            var polygon = current ?? [point]
            switch cmd.uppercased() {
            case "L":
                point = try next()
                polygon.append(point)
                lastControl = nil
            case "H":
                let x = try number()
                point = DotPoint(x: relative ? point.x + x : x, y: point.y)
                polygon.append(point)
                lastControl = nil
            case "V":
                let y = try number()
                point = DotPoint(x: point.x, y: relative ? point.y + y : y)
                polygon.append(point)
                lastControl = nil
            case "C":
                let c1 = try next()
                let c2 = try next()
                let end = try next()
                polygon += cubic(point, c1, c2, end, steps: cubicSteps)
                point = end
                lastControl = nil
            case "Q":
                let c1 = try next()
                let end = try next()
                polygon += quad(point, c1, end, steps: quadSteps)
                point = end
                lastControl = c1
            case "T":
                let c1 = lastControl.map { DotPoint(x: 2 * point.x - $0.x, y: 2 * point.y - $0.y) } ?? point
                let end = try next()
                polygon += quad(point, c1, end, steps: quadSteps)
                point = end
                lastControl = c1
            case "A":
                let rx = try number()
                let ry = try number()
                let rotation = try number()
                let large = try number() != 0
                let sweep = try number() != 0
                let end = try next()
                polygon += arc(from: point, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep, to: end)
                point = end
                lastControl = nil
            default:
                throw DotPathError.unknownCommand(cmd)
            }
            current = polygon
        }
        finish()
        return polygons
    }

    /// Points along a cubic Bézier after `p0`, ending exactly on `p3`.
    static func cubic(_ p0: DotPoint, _ p1: DotPoint, _ p2: DotPoint, _ p3: DotPoint, steps: Int) -> [DotPoint] {
        var points: [DotPoint] = []
        for k in 1...steps {
            if k == steps {
                points.append(p3)
                break
            }
            let t = Double(k) / Double(steps)
            let u = 1 - t
            let a = u * u * u
            let b = 3 * u * u * t
            let c = 3 * u * t * t
            let e = t * t * t
            points.append(DotPoint(
                x: a * p0.x + b * p1.x + c * p2.x + e * p3.x,
                y: a * p0.y + b * p1.y + c * p2.y + e * p3.y
            ))
        }
        return points
    }

    /// Points along a quadratic Bézier after `p0`, ending exactly on `p2`.
    static func quad(_ p0: DotPoint, _ p1: DotPoint, _ p2: DotPoint, steps: Int) -> [DotPoint] {
        var points: [DotPoint] = []
        for k in 1...steps {
            if k == steps {
                points.append(p2)
                break
            }
            let t = Double(k) / Double(steps)
            let u = 1 - t
            let a = u * u
            let b = 2 * u * t
            let c = t * t
            points.append(DotPoint(x: a * p0.x + b * p1.x + c * p2.x, y: a * p0.y + b * p1.y + c * p2.y))
        }
        return points
    }

    /// Points along an SVG elliptical arc after `p1`, ending exactly on
    /// `p2`: the endpoint-to-centre conversion of SVG 1.1, appendix F.6.5.
    static func arc(
        from p1: DotPoint, rx rxIn: Double, ry ryIn: Double, rotation: Double,
        large: Bool, sweep: Bool, to p2: DotPoint
    ) -> [DotPoint] {
        if p1 == p2 { return [] }
        if rxIn == 0 || ryIn == 0 { return [p2] }
        var rx = abs(rxIn)
        var ry = abs(ryIn)
        let phi = rotation * Double.pi / 180
        let cp = cos(phi)
        let sp = sin(phi)
        let dx = (p1.x - p2.x) / 2
        let dy = (p1.y - p2.y) / 2
        let x1p = cp * dx + sp * dy
        let y1p = -sp * dx + cp * dy
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 {
            let s = lambda.squareRoot()
            rx *= s
            ry *= s
        }
        let numerator = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
        let denominator = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        var coefficient = max(0, numerator / denominator).squareRoot()
        if large == sweep { coefficient = -coefficient }
        let cxp = coefficient * (rx * y1p / ry)
        let cyp = coefficient * -(ry * x1p / rx)
        let cx = cp * cxp - sp * cyp + (p1.x + p2.x) / 2
        let cy = sp * cxp + cp * cyp + (p1.y + p2.y) / 2
        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        }
        let theta = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
        var delta = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
        if !sweep, delta > 0 { delta -= 2 * Double.pi }
        if sweep, delta < 0 { delta += 2 * Double.pi }
        let steps = max(1, Int((abs(delta) / arcStep).rounded(.up)))
        var points: [DotPoint] = []
        for k in 1...steps {
            if k == steps {
                points.append(p2)
                break
            }
            let t = theta + delta * Double(k) / Double(steps)
            let ex = rx * cos(t)
            let ey = ry * sin(t)
            points.append(DotPoint(x: cp * ex - sp * ey + cx, y: sp * ex + cp * ey + cy))
        }
        return points
    }
}
