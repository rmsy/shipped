// 0.1 design, kept only because the 0.1 screens in ios/Shipped/Views still
// draw with it. Nothing new may use it. It goes when #88 deletes those
// screens (follow-up: #151).

import SwiftUI
import SharedKit

struct RingProgress: View {
    /// Clamped to 0…1 when rendered.
    let progress: Double
    let met: Bool
    let palette: Palette
    let theme: Theme
    var diameter: CGFloat = 128
    var stroke: CGFloat = 8

    var body: some View {
        let clamped = max(0, min(1, progress))
        ZStack {
            Circle()
                .stroke(theme.sep, lineWidth: stroke)
            Circle()
                .trim(from: 0, to: max(0.001, clamped))
                .stroke(
                    met ? palette.accent : palette.accentDeep,
                    style: StrokeStyle(lineWidth: stroke, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: clamped)
        }
        .frame(width: diameter, height: diameter)
    }
}
