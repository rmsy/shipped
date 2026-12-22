// Signature.swift
// The signature on the promise: strokes of ink, thicker where the finger
// slows, as the prototype's pen draws them. It lives only while the step is
// on screen: it is never saved or sent.
import SwiftUI

struct Signature: Equatable {
    struct Point: Equatable {
        var x: CGFloat
        var y: CGFloat
        /// Half the ink's width here.
        var radius: CGFloat
    }

    private(set) var strokes: [[Point]] = []
    /// When the last point was added, for the pen's speed.
    private var lastTime: Date = .distantPast

    /// A tap leaves a dot, which isn't a signature yet.
    var isSigned: Bool { strokes.contains { $0.count > 1 } }
    var isEmpty: Bool { strokes.isEmpty }

    /// Puts the pen down.
    mutating func begin(at point: CGPoint, time: Date, in size: CGSize) {
        strokes.append([])
        add(point, time: time, in: size)
    }

    /// Draws on to `point`, kept inside the pad. Movement too small to see
    /// adds nothing.
    mutating func add(_ point: CGPoint, time: Date, in size: CGSize) {
        guard !strokes.isEmpty else { return }
        let x = min(max(point.x, 0), size.width)
        let y = min(max(point.y, 0), size.height)
        var radius: CGFloat = 2.5
        if let last = strokes[strokes.count - 1].last {
            let distance = hypot(x - last.x, y - last.y)
            guard distance >= 0.7 else { return }
            let milliseconds = max(4, time.timeIntervalSince(lastTime) * 1000)
            let speed = distance / milliseconds
            let wanted = 1.25 + 2.1 / (1 + speed * 1.65)
            radius = last.radius + (wanted - last.radius) * 0.46
        }
        strokes[strokes.count - 1].append(Point(x: x, y: y, radius: radius))
        lastTime = time
    }

    mutating func clear() { self = Signature() }

    /// A signature drawn for someone who can't draw one, in a pad of
    /// `size`: the prototype's.
    static func drawn(in size: CGSize) -> Signature {
        let points: [[(CGFloat, CGFloat)]] = [
            [(68, 575), (82, 543), (124, 486), (149, 477), (130, 519), (82, 554), (153, 536)],
            [(131, 558), (156, 487), (168, 477), (146, 535), (139, 556), (174, 523), (164, 556), (194, 526),
             (182, 560), (200, 552), (218, 534), (210, 551), (227, 549), (250, 534), (264, 547), (305, 526)],
            [(130, 578), (180, 567), (283, 554), (319, 554)],
        ]
        // Where the prototype's pad is on its phone.
        let pad = CGRect(x: 0, y: 435, width: 390, height: 202)
        let scale = min(size.width / pad.width, size.height / pad.height)
        var signature = Signature()
        signature.strokes = points.map { stroke in
            stroke.enumerated().map { index, point in
                Point(
                    x: size.width / 2 + (point.0 - pad.midX) * scale,
                    y: size.height / 2 + (point.1 - pad.midY) * scale,
                    radius: index == stroke.count - 1 ? 1.3 : 2.6
                )
            }
        }
        return signature
    }
}

#if DEBUG
extension Signature {
    /// Signed from the start, for a scene: the pad on the prototype's phone.
    static let sample = Signature.drawn(in: CGSize(width: 342, height: 170))
}
#endif

/// The ink, in the foreground style: a smooth curve through each stroke's
/// points. Curves of about the same width are drawn as one path, so a long
/// signature costs no more to draw than a short one.
struct SignatureInk: View {
    let signature: Signature

    var body: some View {
        Canvas { context, _ in
            var dots = Path()
            var curves: [Int: Path] = [:]
            for stroke in signature.strokes {
                guard var from = stroke.first else { continue }
                dots.addEllipse(in: CGRect(x: from.x - from.radius, y: from.y - from.radius,
                                           width: 2 * from.radius, height: 2 * from.radius))
                for index in stroke.indices.dropFirst() {
                    // Curves meet halfway between points, so they join
                    // without corners.
                    let through = stroke[index]
                    let to = index == stroke.count - 1 ? through : Self.middle(through, stroke[index + 1])
                    let width = Int(((from.radius + to.radius) * Self.widthsPerPoint).rounded())
                    curves[width, default: Path()].move(to: CGPoint(x: from.x, y: from.y))
                    curves[width, default: Path()].addQuadCurve(
                        to: CGPoint(x: to.x, y: to.y), control: CGPoint(x: through.x, y: through.y))
                    from = to
                }
            }
            context.fill(dots, with: .foreground)
            for (width, path) in curves {
                let style = StrokeStyle(lineWidth: CGFloat(width) / Self.widthsPerPoint, lineCap: .round)
                context.stroke(path, with: .foreground, style: style)
            }
        }
    }

    /// Widths are drawn to a tenth of a point.
    private static let widthsPerPoint: CGFloat = 10

    private static func middle(_ a: Signature.Point, _ b: Signature.Point) -> Signature.Point {
        Signature.Point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, radius: (a.radius + b.radius) / 2)
    }
}
