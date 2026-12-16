// 0.1 design, kept only because the 0.1 screens in ios/Shipped/Views still
// draw with it. Nothing new may use it. It goes when #88 deletes those
// screens (follow-up: #151).

import SwiftUI
import SharedKit

struct CommitGrid: View {
    let data: [[Int]]
    let palette: Palette
    let theme: Theme
    var cell: CGFloat = 8
    var gap: CGFloat = 2.5
    var radius: CGFloat = 1.8
    /// (week, day) of the cell to outline with `accentDeep`.
    var highlight: (Int, Int)? = nil

    var body: some View {
        Canvas { ctx, size in
            guard !data.isEmpty else { return }
            let weeks = data.count
            let days = data[0].count
            let w = size.width
            let h = size.height
            let totalW = CGFloat(weeks) * cell + CGFloat(weeks - 1) * gap
            let totalH = CGFloat(days) * cell + CGFloat(days - 1) * gap
            let scale = min(w / totalW, h / totalH)
            let drawnW = totalW * scale
            let drawnH = totalH * scale
            let offsetX = (w - drawnW) / 2
            let offsetY = (h - drawnH) / 2
            let drawCell = cell * scale
            let drawGap = gap * scale
            let drawRadius = radius * scale

            for (wi, col) in data.enumerated() {
                for (di, lvl) in col.enumerated() {
                    let x = offsetX + CGFloat(wi) * (drawCell + drawGap)
                    let y = offsetY + CGFloat(di) * (drawCell + drawGap)
                    let rect = CGRect(x: x, y: y, width: drawCell, height: drawCell)
                    let color = lvl == 0 ? theme.empty : palette.scale[min(lvl, 4)]
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: drawRadius),
                        with: .color(color)
                    )
                    if let hl = highlight, hl.0 == wi, hl.1 == di {
                        ctx.stroke(
                            Path(roundedRect: rect.insetBy(dx: -1, dy: -1), cornerRadius: drawRadius + 1),
                            with: .color(palette.accentDeep),
                            lineWidth: 1.5
                        )
                    }
                }
            }
        }
        .aspectRatio(
            Double(CommitGridData.weeks) * Double(cell + gap) / (Double(CommitGridData.days) * Double(cell + gap)),
            contentMode: .fit
        )
    }
}

/// Compact horizontal legend: `less ▫▫▫▫▫ more`.
struct CommitGridLegend: View {
    let palette: Palette
    let theme: Theme

    var body: some View {
        HStack(spacing: 4) {
            Text("less").font(Tokens.mono(10))
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(i == 0 ? theme.empty : palette.scale[i])
                    .frame(width: 9, height: 9)
            }
            Text("more").font(Tokens.mono(10))
        }
        .foregroundStyle(theme.sec)
    }
}

/// Horizontal strip of N cells for the 20-day Blocker trail + preview use.
struct CommitGridStrip: View {
    let levels: [Int]
    let palette: Palette
    let theme: Theme
    var highlightLast: Bool = true

    var body: some View {
        GeometryReader { geo in
            let count = max(levels.count, 1)
            let gap: CGFloat = 5
            let totalGap = gap * CGFloat(count - 1)
            let size = max(0, (geo.size.width - totalGap) / CGFloat(count))
            HStack(spacing: gap) {
                ForEach(Array(levels.enumerated()), id: \.offset) { (i, lvl) in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(lvl == 0 ? theme.empty : palette.scale[min(lvl, 4)])
                        .frame(width: size, height: size)
                        .overlay(
                            Group {
                                if highlightLast && i == count - 1 {
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(palette.accentDeep, lineWidth: 2)
                                        .padding(-1)
                                }
                            }
                        )
                }
            }
        }
        .aspectRatio(CGFloat(levels.count), contentMode: .fit)
    }
}
