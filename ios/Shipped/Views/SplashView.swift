import SwiftUI
import CoreMotion
import SharedKit

struct SplashView: View {
    let palette: Palette
    let theme: Theme
    let isDark: Bool
    var onDone: () -> Void

    private let titleFadeSeconds: Double = 1.2
    private let titleStartDelay: Double = 0.5
    private let caretExtraDelay: Double = 0.4

    private let startDate = Date()
    @State private var phaseOffset = Double.random(in: 0..<1000)
    @State private var dragY: CGFloat = 0
    @State private var dismissing = false
    @StateObject private var motion = MotionTilt()

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSince(startDate)
            let animT = t + phaseOffset
            let titleT = clampUnit((t - titleStartDelay) / titleFadeSeconds)
            let caretT = clampUnit((t - (titleStartDelay + titleFadeSeconds + caretExtraDelay)) / 0.6)
            let caretBounce = caretT > 0 ? sin(t * 2.2) * 4 - 2 : 0

            ZStack {
                (isDark ? Color(hex: "#0d1117") : Color(hex: "#ffffff"))
                    .ignoresSafeArea()
                GlowMesh(
                    t: animT,
                    tilt: motion.tilt,
                    palette: palette,
                    isDark: isDark
                )
                .ignoresSafeArea()
                Wordmark(palette: palette, isDark: isDark)
                    .opacity(titleT)
                    .offset(y: -30)
                VStack {
                    Spacer()
                    CaretAffordance(isDark: isDark)
                        .opacity(caretT)
                        .offset(y: CGFloat(caretBounce))
                        .allowsHitTesting(caretT > 0.5)
                        .onTapGesture { beginDismiss() }
                        .padding(.bottom, 50)
                }
            }
            .offset(y: dismissing ? -1200 : dragY)
            .opacity(opacityDuringDrag())
            .animation(dismissing ? .easeOut(duration: 0.48) : (isDragging ? nil : .spring(response: 0.28, dampingFraction: 0.85)), value: dragY)
            .animation(.easeOut(duration: 0.36), value: dismissing)
            .gesture(dragGesture)
        }
        .onAppear { motion.start() }
        .onDisappear { motion.stop() }
    }

    // MARK: - Drag

    @State private var isDragging = false

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                isDragging = true
                let dy = g.translation.height
                dragY = dy < 0 ? dy : dy * 0.2
            }
            .onEnded { g in
                isDragging = false
                let dy = g.translation.height
                let predicted = g.predictedEndTranslation.height
                if dy < -80 || predicted < -200 {
                    beginDismiss()
                } else {
                    dragY = 0
                }
            }
    }

    private func beginDismiss() {
        guard !dismissing else { return }
        dismissing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) {
            onDone()
        }
    }

    private func opacityDuringDrag() -> Double {
        if dismissing { return 0 }
        let fade = 1 + Double(dragY) / 400
        return max(0.4, min(1, fade))
    }
}

// MARK: - Wordmark

private struct Wordmark: View {
    let palette: Palette
    let isDark: Bool

    var body: some View {
        VStack(spacing: 6) {
            Text("Shipped")
                .font(.system(size: 52, weight: .heavy))
                .tracking(-1.6)
                .foregroundStyle(isDark ? .white : .black)
            Text("EARN YOUR SCROLL")
                .font(Tokens.mono(12, weight: .medium))
                .tracking(1.2)
                .foregroundStyle(palette.accentDeep)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.black.opacity(isDark ? 0.6 : 0.1), radius: 20, x: 0, y: 10)
    }
}

// MARK: - Caret

private struct CaretAffordance: View {
    let isDark: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "chevron.up")
                .font(.system(size: 16, weight: .semibold))
            Text("SCROLL TO CONTINUE")
                .font(Tokens.mono(12, weight: .medium))
                .tracking(1.4)
        }
        .foregroundStyle(isDark ? Color.white.opacity(0.78) : Color.black.opacity(0.66))
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

// MARK: - GlowMesh

private struct GlowMesh: View {
    let t: Double
    let tilt: CGSize
    let palette: Palette
    let isDark: Bool

    private let cols = 6
    private let rows = 12
    private let overscan = 1

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let w = size.width, h = size.height
                let totalCols = cols + overscan * 2
                let totalRows = rows + overscan * 2
                let tt = t * 0.45

                // Vertex positions [r][c] — r/c include the overscan margin.
                var verts: [[CGPoint]] = []
                var heights: [[Double]] = []
                for r in 0...totalRows {
                    var row: [CGPoint] = []
                    var hr: [Double] = []
                    for c in 0...totalCols {
                        let u = (Double(c) - Double(overscan)) / Double(cols)
                        let v = (Double(r) - Double(overscan)) / Double(rows)
                        let height =
                            sin(v * 3.2 + tt * 0.8) * 0.6 +
                            sin(u * 2.4 + v * 2.1 + tt * 0.55) * 0.45 +
                            cos(u * 4.1 - tt * 0.4) * 0.25 +
                            sin(u * 6.0 + v * 1.5 + tt * 1.1) * 0.12
                        let dy = height * 28
                        let squeeze = 1 + height * 0.05
                        let cx = (u - 0.5) * squeeze + 0.5
                        let dx = sin(v * 3.0 + tt * 0.6) * 6
                        let edgeFalloff = max(0, 1 - abs(u - 0.5) * 0.6 - abs(v - 0.5) * 0.4)
                        let px = Double(tilt.width) * 18 * edgeFalloff
                        let py = Double(tilt.height) * 14 * edgeFalloff
                        row.append(CGPoint(
                            x: cx * w + dx + px,
                            y: v * h + dy + py
                        ))
                        hr.append(height)
                    }
                    verts.append(row)
                    heights.append(hr)
                }

                let fillColor = palette.scale[3]
                let lineColor = palette.scale[4]

                // Fills
                for r in 0..<totalRows {
                    for c in 0..<totalCols {
                        let p00 = verts[r][c]
                        let p10 = verts[r][c + 1]
                        let p11 = verts[r + 1][c + 1]
                        let p01 = verts[r + 1][c]
                        let avgH = (heights[r][c] + heights[r][c + 1] + heights[r + 1][c + 1] + heights[r + 1][c]) / 4
                        let norm = (avgH + 1.5) / 3
                        let i = r * cols + c
                        let seed1 = fract(sin(Double(i) * 12.9 + 4.3) * 1000)
                        let seed2 = fract(sin(Double(i) * 7.1 + 1.7) * 1000)
                        let seed3 = fract(sin(Double(i) * 3.3 + 9.1) * 1000)
                        let b1 = (sin(tt * 0.55 + seed1 * .pi * 2) + 1) / 2
                        let b2 = (sin(tt * 0.85 + seed2 * .pi * 2 + Double(r) * 0.3) + 1) / 2
                        let b3 = (sin(tt * 1.05 + seed3 * .pi * 2 + Double(c) * 0.4) + 1) / 2
                        let intensity = 0.22 * norm + 0.30 * b1 + 0.22 * b2 + 0.14 * b3
                        let opacity = 0.05 + intensity * 0.22
                        var path = Path()
                        path.move(to: p00)
                        path.addLine(to: p10)
                        path.addLine(to: p11)
                        path.addLine(to: p01)
                        path.closeSubpath()
                        ctx.fill(path, with: .color(fillColor.opacity(opacity)))
                    }
                }

                // Horizontal edge lines
                for r in 0...totalRows {
                    for c in 0..<totalCols {
                        let a = verts[r][c], b = verts[r][c + 1]
                        let avgH = (heights[r][c] + heights[r][c + 1]) / 2
                        let norm = (avgH + 1.5) / 3
                        let wiggle = (sin(tt * 0.8 + Double(r * cols + c) * 0.7) + 1) / 2
                        let op = 0.16 + norm * 0.30 + wiggle * 0.06
                        var p = Path()
                        p.move(to: a)
                        p.addLine(to: b)
                        ctx.stroke(p, with: .color(lineColor.opacity(op)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    }
                }
                // Vertical edge lines
                for c in 0...totalCols {
                    for r in 0..<totalRows {
                        let a = verts[r][c], b = verts[r + 1][c]
                        let avgH = (heights[r][c] + heights[r + 1][c]) / 2
                        let norm = (avgH + 1.5) / 3
                        let wiggle = (sin(tt * 0.8 + Double(r * cols + c) * 0.7 + 1.3) + 1) / 2
                        let op = 0.16 + norm * 0.30 + wiggle * 0.06
                        var p = Path()
                        p.move(to: a)
                        p.addLine(to: b)
                        ctx.stroke(p, with: .color(lineColor.opacity(op)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    }
                }
            }
            .overlay(
                RadialGradient(
                    colors: [
                        Color.clear,
                        isDark ? Color(hex: "#0d1117").opacity(0.65) : Color.white.opacity(0.88)
                    ],
                    center: .center,
                    startRadius: min(geo.size.width, geo.size.height) * 0.12,
                    endRadius: max(geo.size.width, geo.size.height) * 0.7
                )
                .allowsHitTesting(false)
            )
        }
    }
}

// MARK: - MotionTilt

/// CoreMotion roll/pitch → smoothed tilt (-1…1 each axis). No-op when the
/// device doesn't report motion (simulator); the mesh stays centered.
@MainActor
final class MotionTilt: ObservableObject {
    @Published private(set) var tilt: CGSize = .zero
    private let manager = CMMotionManager()
    private var target: CGSize = .zero
    private var display: CADisplayLink?

    func start() {
        guard manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            // gamma: left-right tilt; beta: front-back tilt.
            let nx = max(-1, min(1, motion.attitude.roll / (.pi / 6)))
            let ny = max(-1, min(1, (motion.attitude.pitch - .pi / 6) / (.pi / 6)))
            self.target = CGSize(width: nx, height: ny)
        }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        display = link
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        display?.invalidate()
        display = nil
    }

    @objc private func tick() {
        let easing = 0.08
        let dx = target.width - tilt.width
        let dy = target.height - tilt.height
        if abs(dx) < 0.0005 && abs(dy) < 0.0005 { return }
        tilt = CGSize(width: tilt.width + dx * easing, height: tilt.height + dy * easing)
    }
}

private func clampUnit(_ x: Double) -> Double { min(1, max(0, x)) }
private func fract(_ x: Double) -> Double { abs(x - floor(x)) }
