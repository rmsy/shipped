// HistoryCell.swift
// One day on History: a 42-point square with corners of 11, shaded by its
// commits. Every state a day can be in has a mark as well as a colour, so
// colour is never the only signal:
// - today: a ring inside the cell;
// - a day off: a short bar across its middle;
// - a lapsed day: a slash;
// - the goal met: a dot, under Differentiate Without Color.
// The selected day gets a ring outside the cell in the text colour, and
// under Increase Contrast every shaded cell gets an edge.
//
// The shade and the goal are separate: a day off with many commits keeps
// its true shade, and only a day that was held to its goal and met it gets
// the dot.
import SwiftUI
import SharedKit

struct HistoryCell: View {
    /// nil for a day still to come or before setup: drawn as nothing.
    let level: HistoryLevel?
    /// Whether the day was held to its goal and met it, which the shade
    /// alone can't say: a day off can be shaded as full as a met day.
    let isGoalMet: Bool
    /// How the day ended, for its mark: a bar for a day off, a slash for a
    /// lapsed day, none for a counting day or one with no kind.
    let kind: DayKind?
    let isToday: Bool
    let isSelected: Bool
    let side: CGFloat

    init(
        level: HistoryLevel?,
        isGoalMet: Bool,
        kind: DayKind? = nil,
        isToday: Bool = false,
        isSelected: Bool = false,
        side: CGFloat = Size.historyCell
    ) {
        self.level = level
        self.isGoalMet = isGoalMet
        self.kind = kind
        self.isToday = isToday
        self.isSelected = isSelected
        self.side = side
    }

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    /// The colour of the marks on a cell of `level`: the text colour on the
    /// paler shades, black on the goal-met oranges, where white would be
    /// under 3:1 in dark.
    static func ink(on level: HistoryLevel?) -> ColorToken {
        level?.isGoalMet == true ? ShippedColor.onBrand : ShippedColor.textPrimary
    }

    var body: some View {
        let scale = side / Size.historyCell
        let radius = Radius.historyCell * scale
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let ink = Self.ink(on: level).color
        shape
            .fill(level?.color.color ?? Color.clear)
            .increasedContrastEdge(shape, when: level != nil)
            .overlay {
                if isToday {
                    let inset = Spacing.xs * scale
                    RoundedRectangle(cornerRadius: max(0, radius - inset), style: .continuous)
                        .strokeBorder(ink, lineWidth: Size.selectionRing)
                        .padding(inset)
                }
            }
            .overlay {
                if let mark = kindMark {
                    Capsule()
                        .fill(ink)
                        .frame(width: mark.length * scale, height: Self.markLine(length: mark.length * scale))
                        .rotationEffect(.degrees(mark.angle))
                }
            }
            .overlay {
                if differentiateWithoutColor, isGoalMet {
                    let dot = Size.historyGoalDot * scale
                    Circle()
                        .fill(ink)
                        .frame(width: dot, height: dot)
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: radius + Size.selectionRing, style: .continuous)
                        .strokeBorder(.textPrimary, lineWidth: Size.selectionRing)
                        .padding(-Size.selectionRing)
                }
            }
            .frame(width: side, height: side)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The bar's or slash's thickness: the full line, or a quarter of the
    /// mark's length on a cell so small (the year art's) that the full line
    /// would make the mark a dot.
    static func markLine(length: CGFloat) -> CGFloat {
        min(Size.historyMarkLine, length / 4)
    }

    /// A bar across a day off, a slash across a lapsed day.
    private var kindMark: (length: CGFloat, angle: Double)? {
        switch kind {
        case .dayOff: return (Size.historyDayOffBar, 0)
        case .lapsed: return (Size.historyLapsedSlash, -45)
        case .counting, nil: return nil
        }
    }
}

/// The marks inside a History cell, at its full 42 points; a smaller cell
/// scales the lengths with its side and keeps the line, until the line
/// would be more than a quarter of the mark's length.
extension Size {
    /// The day-off bar's and lapsed slash's thickness.
    static let historyMarkLine: CGFloat = 3
    /// The day-off bar's length.
    static let historyDayOffBar: CGFloat = 17
    /// The lapsed slash's length.
    static let historyLapsedSlash: CGFloat = 21
    /// The goal-met dot's diameter.
    static let historyGoalDot: CGFloat = 8
}

#if DEBUG
struct HistoryCellPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            // Every shade, then a day still to come.
            HStack(spacing: Spacing.xs) {
                ForEach(HistoryLevel.allCases, id: \.self) { level in
                    HistoryCell(level: level, isGoalMet: level.isGoalMet)
                }
                HistoryCell(level: nil, isGoalMet: false)
            }
            // Today: short of the goal, selected; met; met on a day off.
            HStack(spacing: Spacing.xs) {
                HistoryCell(level: .partial, isGoalMet: false, isToday: true, isSelected: true)
                HistoryCell(level: .met, isGoalMet: true, isToday: true)
                HistoryCell(level: .empty, isGoalMet: false, kind: .dayOff, isToday: true)
                HistoryCell(level: .high, isGoalMet: false, kind: .dayOff, isToday: true)
            }
            // Days off and lapsed days, from no commits to many: the shade
            // is true, and no goal-met dot.
            ForEach([DayKind.dayOff, .lapsed], id: \.self) { kind in
                HStack(spacing: Spacing.xs) {
                    ForEach(HistoryLevel.allCases, id: \.self) { level in
                        HistoryCell(level: level, isGoalMet: false, kind: kind)
                    }
                }
            }
        }
    }
}

#Preview("Light") { DesignSystemPreview(.light) { HistoryCellPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { HistoryCellPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { HistoryCellPreview() } }
#endif
