// HistoryDayCell.swift
// One day of History's grid: the design system's HistoryCell, shaded by the
// day's level, with a mark for each state the cell itself doesn't draw, so
// no state rests on colour alone:
// - today: a ring inside the cell;
// - a day off: a short bar across its middle;
// - a lapsed day: a slash;
// - before setup and still to come: nothing, not even the empty grey.
// A day that met its goal gets HistoryCell's own dot under Differentiate
// Without Color.
import SwiftUI
import SharedKit

struct HistoryDayCell: View {
    let day: HistoryDay
    let isSelected: Bool
    let side: CGFloat

    var body: some View {
        HistoryCell(level: day.level, isSelected: isSelected, side: side)
            .overlay { kindMark }
            .overlay { todayMark }
    }

    private var scale: CGFloat { side / Size.historyCell }

    @ViewBuilder private var todayMark: some View {
        if day.isToday {
            let inset = Spacing.xs * scale
            RoundedRectangle(cornerRadius: max(0, Radius.historyCell * scale - inset), style: .continuous)
                .strokeBorder(.textPrimary, lineWidth: Size.selectionRing)
                .padding(inset)
        }
    }

    /// A bar across a day off, a slash across a lapsed day.
    @ViewBuilder private var kindMark: some View {
        if let mark = markShape {
            Capsule()
                .fill(.textSecondary)
                .frame(width: side * mark.width, height: Size.selectionRing * 1.5)
                .rotationEffect(.degrees(mark.angle))
        }
    }

    private var markShape: (width: CGFloat, angle: Double)? {
        switch day.kind {
        case .dayOff: return (0.4, 0)
        case .lapsed: return (0.5, -45)
        case .upcoming, .beforeInstall, .counting, .unrecorded: return nil
        }
    }
}
