// HistoryCell.swift
// One day on History: a 42-point square with corners of 11, shaded by its
// level. The selected day gets a ring in the text colour. A day that met
// the goal also gets a mark under Differentiate Without Color, so colour is
// never the only signal; under Increase Contrast every cell gets an edge.
import SwiftUI
import SharedKit

struct HistoryCell: View {
    /// nil for a day still to come: an empty outline-free square.
    let level: HistoryLevel?
    var isSelected: Bool = false
    var side: CGFloat = Size.historyCell

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        let radius = Radius.historyCell * side / Size.historyCell
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(level?.color.color ?? Color.clear)
            .increasedContrastEdge(shape, when: level != nil)
            .overlay {
                if differentiateWithoutColor, let level, level.isGoalMet {
                    Circle()
                        .fill(Color.onBrand)
                        .frame(width: side * 0.2, height: side * 0.2)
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
}

#if DEBUG
struct HistoryCellPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(spacing: Spacing.xs) {
                ForEach(HistoryLevel.allCases, id: \.self) { level in
                    HistoryCell(level: level)
                }
                HistoryCell(level: nil)
            }
            HStack(spacing: Spacing.xs) {
                HistoryCell(level: .partial, isSelected: true)
                HistoryCell(level: .met)
            }
        }
    }
}

#Preview("Light") { DesignSystemPreview(.light) { HistoryCellPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { HistoryCellPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { HistoryCellPreview() } }
#endif
