// Deterministic placeholder year-heatmap data, ported from `tokens.jsx`.
// In SharedKit so extensions can render the same grid as the main app.
// Replace with real GitHub contributions data when issue #7 lands.
import Foundation

public enum CommitGridData {
    public static let weeks = 53
    public static let days = 7

    /// Deterministic pseudo-random noise, matches `seededNoise` in
    /// `tokens.jsx`. Stable across versions so designs read the same.
    public static func seededNoise(_ i: Int, seed: Int) -> Double {
        let x = sin(Double(i) * 9301 + Double(seed) * 49297) * 233280
        return x - floor(x)
    }

    /// Builds a 53-column × 7-row grid of levels (0…4). Port of
    /// `tokens.jsx → buildYearData`. Use for previews + until real GitHub
    /// contribution data is fetched (see issue #7).
    public static func buildYearData(seed: Int = 11) -> [[Int]] {
        var out: [[Int]] = []
        for w in 0..<weeks {
            var col: [Int] = []
            for d in 0..<days {
                let i = w * days + d
                let r = seededNoise(i, seed: seed)
                let momentum = 0.35 + 0.3 * sin((Double(w) / Double(weeks)) * .pi * 1.2)
                let weekendBias: Double = (d == 0 || d == 6) ? -0.18 : 0
                let score = r + momentum + weekendBias
                var level = 0
                if score > 0.55 { level = 1 }
                if score > 0.80 { level = 2 }
                if score > 1.05 { level = 3 }
                if score > 1.30 { level = 4 }
                if w == 12 && d > 1 { level = 0 }
                if w == 37 && d < 5 { level = 0 }
                col.append(level)
            }
            out.append(col)
        }
        return out
    }

    /// The last 20 days of a year grid, flattened in column-major order.
    public static func last20Days(from grid: [[Int]]) -> [Int] {
        let flat = grid.flatMap { $0 }
        return Array(flat.suffix(20))
    }
}
