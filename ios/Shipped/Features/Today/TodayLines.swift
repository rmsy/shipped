// TodayLines.swift
import SwiftUI

/// Today's two lines under the count, as they sit on the fill. The lines
/// come from Motivation (#125), which picks them for the moment; this is
/// the one place Today asks for them.
struct TodayLinesView: View {
    let count: Int
    let goal: Int
    let isGoalMet: Bool

    var body: some View {
        MotivationLinesView(count: count, goal: goal, isGoalMet: isGoalMet)
    }
}
