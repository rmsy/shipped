// DotField.swift
// The onboarding's dots (#107): a field of dots that forms a number, a
// silhouette, the paywall's grid or the week, and moves between them as the
// onboarding prototype does. One Canvas, drawn once a frame.
import SharedKit
import SwiftUI

/// The onboarding's dots. Give it a shape; give it another and the dots
/// fly there (or cross-fade, under Reduce Motion).
///
/// It fills the space it is offered and scales the prototype's 390-point
/// phone to that width (or less, if the space is too short for the shape).
/// Dots in flight may cross its edges, as they cross the prototype's
/// screen: leave room around it rather than clipping it.
///
/// It is decorative to VoiceOver unless it has a `label`, except that a
/// number is read as that number.
struct DotField: View {
    let shape: DotShape
    /// The dots' colour. Nil draws them in the foreground style, like
    /// text beside them. The lit flame draws in its own fire colours.
    let tint: Color?
    let label: Text?
    /// Set a new one to send a ripple through the dots.
    let ripple: DotRipple?
    /// Whether the dots part around a finger.
    let isInteractive: Bool

    init(
        shape: DotShape,
        tint: Color? = nil,
        label: Text? = nil,
        ripple: DotRipple? = nil,
        isInteractive: Bool = true
    ) {
        self.shape = shape
        self.tint = tint
        self.label = label
        self.ripple = ripple
        self.isInteractive = isInteractive
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine = DotFieldEngine()
    @State private var settled = false
    @State private var softTaps = 0
    @GestureState private var finger: DotPoint?

    var body: some View {
        GeometryReader { proxy in
            let scale = DotFieldGeometry.scale(for: proxy.size, shape: shape)
            let overscan = DotFieldGeometry.overscan * scale
            // Under Reduce Motion the field is still, so it stops drawing
            // once a cross-fade has finished.
            let paused = reduceMotion && settled
            Color.clear
                .contentShape(Rectangle())
                .gesture(touches(size: proxy.size, scale: scale), including: isInteractive ? .all : .none)
                .background {
                    // Centred on the container and larger than it, so dots
                    // in flight are not cut off at its edges.
                    TimelineView(.animation(minimumInterval: nil, paused: paused)) { timeline in
                        Canvas { context, size in
                            let layers = engine.layers(
                                at: timeline.date.timeIntervalSinceReferenceDate,
                                reduceMotion: reduceMotion
                            )
                            DotFieldRenderer(tint: tint, scale: scale, size: size).draw(layers, in: &context)
                        }
                    }
                    .frame(width: proxy.size.width + 2 * overscan, height: proxy.size.height + 2 * overscan)
                    .allowsHitTesting(false)
                }
        }
        .onChange(of: shape, initial: true) {
            engine.show(shape, at: Date.timeIntervalSinceReferenceDate, style: DotTransitionStyle(reduceMotion: reduceMotion))
        }
        .onChange(of: ripple) {
            guard let ripple else { return }
            engine.ripple(ripple, at: Date.timeIntervalSinceReferenceDate, reduceMotion: reduceMotion)
        }
        .task(id: shape) {
            settled = false
            // Only a finished wait settles: a cancelled one belongs to the
            // shape before.
            do {
                try await Task.sleep(for: .milliseconds(DotTransitionStyle.crossFadeDuration + 50))
                settled = true
            } catch {}
        }
        .onChange(of: finger) { old, new in
            // A gesture state resets when the drag ends or is cancelled
            // (a pager taking over), so the dots never stay parted.
            guard let new else {
                engine.touch = nil
                return
            }
            if old == nil {
                let now = Date.timeIntervalSinceReferenceDate
                if engine.touchBegan(at: new, now: now, reduceMotion: reduceMotion) { softTaps += 1 }
            } else {
                engine.touch = new
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: softTaps)
        .modifier(DotFieldAccessibilityModifier(accessibility: DotFieldAccessibility(shape: shape, label: label)))
    }

    private func touches(size: CGSize, scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($finger) { value, finger, _ in
                finger = DotFieldGeometry.reference(value.location, in: size, scale: scale)
            }
    }
}

/// From the field's container to the prototype's 390-point phone.
enum DotFieldGeometry {
    /// Room, in reference points, for dots in flight beyond the field's
    /// frame on each side.
    static let overscan: Double = 120

    /// Points per reference point: the container's width over 390, or
    /// less if it is too short for the shape.
    static func scale(for size: CGSize, shape: DotShape) -> Double {
        let across = Double(size.width) / DotLayouts.referenceWidth
        let down = Double(size.height) / shape.referenceHeight
        return max(0, min(across, down))
    }

    /// A point in the container, in reference points from its centre.
    static func reference(_ point: CGPoint, in size: CGSize, scale: Double) -> DotPoint {
        guard scale > 0 else { return DotPoint(x: 0, y: 0) }
        return DotPoint(
            x: (Double(point.x) - Double(size.width) / 2) / scale,
            y: (Double(point.y) - Double(size.height) / 2) / scale
        )
    }
}

/// What VoiceOver makes of the field.
enum DotFieldAccessibility: Equatable {
    /// Decorative: not read.
    case hidden
    /// Read as the label it was given, as an image.
    case labelled(Text)
    /// A number in dots, read as that number.
    case number(Int)

    init(shape: DotShape, label: Text?) {
        if let label {
            self = .labelled(label)
        } else if case .number(let value) = shape {
            self = .number(max(0, value))
        } else {
            self = .hidden
        }
    }
}

private struct DotFieldAccessibilityModifier: ViewModifier {
    let accessibility: DotFieldAccessibility

    @ViewBuilder
    func body(content: Content) -> some View {
        switch accessibility {
        case .hidden:
            content.accessibilityHidden(true)
        case .labelled(let label):
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isImage)
        case .number(let value):
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(value, format: .number))
        }
    }
}

/// Draws frames into a Canvas. Dots are gathered into one path per colour
/// and opacity (opacity in 32 steps), so a frame of 1,500 dots is a few
/// dozen fills rather than 1,500.
struct DotFieldRenderer {
    let tint: Color?
    let scale: Double
    let size: CGSize

    static let opacitySteps = 32
    /// The tint, then the nine steps of the fire ramp.
    static let colorCount = 1 + DotPalette.fire.count

    func draw(_ layers: [DotLayer], in context: inout GraphicsContext) {
        for layer in layers where layer.opacity > 0 {
            var layerContext = context
            layerContext.opacity = layer.opacity
            if let glow = layer.frame.glow, glow.alpha > 0 { draw(glow, in: layerContext) }
            fill(layer.frame.embers, in: layerContext)
            fill(layer.frame.dots, in: layerContext)
        }
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: Double(size.width) / 2 + x * scale, y: Double(size.height) / 2 + y * scale)
    }

    private func draw(_ glow: FireGlow, in context: GraphicsContext) {
        let centre = point(0, glow.y)
        let radius = glow.radius * scale
        var context = context
        context.opacity *= glow.alpha
        context.fill(
            Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius)),
            with: .radialGradient(DotPalette.glow, center: centre, startRadius: 0, endRadius: radius)
        )
    }

    /// The bucket a dot is drawn in, or nil when it is invisible.
    static func bucket(color: DotColor, alpha: Double) -> Int? {
        let step = Int((dotClamp(alpha) * Double(opacitySteps)).rounded())
        guard step > 0 else { return nil }
        let colorIndex: Int
        switch color {
        case .tint: colorIndex = 0
        case .fire(let index): colorIndex = 1 + min(max(index, 0), DotPalette.fire.count - 1)
        }
        return colorIndex * (opacitySteps + 1) + step
    }

    private func fill(_ dots: [RenderedDot], in context: GraphicsContext) {
        guard !dots.isEmpty else { return }
        var paths = [Path?](repeating: nil, count: Self.colorCount * (Self.opacitySteps + 1))
        var used: [Int] = []
        for dot in dots {
            guard let bucket = Self.bucket(color: dot.color, alpha: dot.alpha) else { continue }
            let centre = point(dot.x, dot.y)
            let r = max(0, dot.r * scale)
            let rect = CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r)
            if paths[bucket] == nil {
                paths[bucket] = Path()
                used.append(bucket)
            }
            paths[bucket]?.addEllipse(in: rect)
        }
        for bucket in used {
            guard let path = paths[bucket] else { continue }
            let colorIndex = bucket / (Self.opacitySteps + 1)
            var bucketContext = context
            bucketContext.opacity *= Double(bucket % (Self.opacitySteps + 1)) / Double(Self.opacitySteps)
            if colorIndex > 0 {
                bucketContext.fill(path, with: .color(DotPalette.fireColors[colorIndex - 1]))
            } else if let tint {
                bucketContext.fill(path, with: .color(tint))
            } else {
                bucketContext.fill(path, with: .foreground)
            }
        }
    }
}

/// The flame's own colours, from the prototype. ShippedColor has no fire
/// ramp, and the flame is the only thing that uses one.
enum DotPalette {
    /// The prototype's `fireColors`: deep orange to near white.
    static let fire: [RGBA] = [
        RGBA(0xFF6500), RGBA(0xFF7400), RGBA(0xFF8400), RGBA(0xFF9500), RGBA(0xFFA00A),
        RGBA(0xFFB321), RGBA(0xFFC943), RGBA(0xFFDF79), RGBA(0xFFF1BD),
    ]

    /// The glow under the lit flame: `#ff8a00`, `#ff600075` at 54%, and
    /// `#ff500000` at the edge.
    static let glow = Gradient(stops: [
        Gradient.Stop(color: color(RGBA(0xFF8A00)), location: 0),
        Gradient.Stop(color: color(RGBA(0xFF6000, alpha: Double(0x75) / 255)), location: 0.54),
        Gradient.Stop(color: color(RGBA(0xFF5000, alpha: 0)), location: 1),
    ])

    /// `fire`, as colours, built once.
    static let fireColors: [Color] = fire.map { DotPalette.color($0) }

    static func color(_ rgba: RGBA) -> Color {
        Color(uiColor: rgba.uiColor)
    }
}
