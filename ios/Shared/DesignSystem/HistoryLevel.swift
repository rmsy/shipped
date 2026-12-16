// HistoryLevel.swift
// How full a day's cell is on History (and on the year art): five levels,
// read from the History board, where the goal is 5 commits and a day with
// 1–2, 3–4, 5–7 and 8 or more commits each get their own shade.
import Foundation

public enum HistoryLevel: Int, CaseIterable, Comparable, Sendable {
    /// No commits.
    case empty = 0
    /// Fewer than half the goal.
    case low
    /// Half the goal or more, but short of it.
    case partial
    /// The goal met.
    case met
    /// At least 1.6 times the goal (8 when the goal is 5).
    case high

    /// The level of a day with `commits` commits against a goal of `goal`.
    public init(commits: Int, goal: Int) {
        let goal = max(goal, 1)
        switch commits {
        case ...0: self = .empty
        case _ where commits * 2 < goal: self = .low
        case _ where commits < goal: self = .partial
        case _ where commits * 5 < goal * 8: self = .met
        default: self = .high
        }
    }

    /// Whether the day's goal was met. The cell shows a mark as well as a
    /// colour for these, so colour is never the only signal.
    public var isGoalMet: Bool { self >= .met }

    /// How much brand orange is mixed into the empty cell, from the board:
    /// 0, 30, 55, 80 and 100 percent.
    public var brandFraction: Double {
        switch self {
        case .empty: return 0
        case .low: return 0.30
        case .partial: return 0.55
        case .met: return 0.80
        case .high: return 1
        }
    }

    /// The cell's fill, built once per level.
    public var color: ColorToken { Self.tokens[rawValue] }

    /// Dark mixes orange into the empty cell's grey (the History board);
    /// light mixes it into white (the Share board's year art), with the
    /// empty cell itself the light surface grey.
    private static let tokens: [ColorToken] = allCases.map { level -> ColorToken in
        if level == .empty { return ShippedColor.surface }
        let brand = ShippedColor.brand
        let fraction = level.brandFraction
        let surface = ShippedColor.surface
        return ColorToken(
            "history.\(level)",
            light: brand.light.mixed(into: .white, fraction: fraction),
            dark: brand.dark.mixed(into: surface.dark, fraction: fraction),
            lightIncreasedContrast: brand.lightIncreasedContrast.mixed(into: .white, fraction: fraction),
            darkIncreasedContrast: brand.darkIncreasedContrast.mixed(
                into: surface.darkIncreasedContrast, fraction: fraction
            )
        )
    }

    public static func < (lhs: HistoryLevel, rhs: HistoryLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
