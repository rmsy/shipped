// HistoryDayCell.swift
// One day of History's grid: the design system's HistoryCell, told the
// day's shade, whether it met its goal, what kind of day it was and
// whether it is today. HistoryCell draws every mark.
import SwiftUI
import SharedKit

struct HistoryDayCell: View {
    let day: HistoryDay
    let isSelected: Bool
    let side: CGFloat

    var body: some View {
        HistoryCell(
            level: day.level,
            isGoalMet: day.isGoalMet,
            kind: day.cellKind,
            isToday: day.isToday,
            isSelected: isSelected,
            side: side
        )
    }
}

extension HistoryDay {
    /// How the day ended, for the cell's mark; `nil` for a day with no
    /// end to mark.
    var cellKind: DayKind? {
        switch kind {
        case .counting: return .counting
        case .dayOff: return .dayOff
        case .lapsed: return .lapsed
        case .upcoming, .beforeInstall, .unrecorded: return nil
        }
    }
}
