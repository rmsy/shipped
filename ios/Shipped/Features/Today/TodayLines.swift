// TodayLines.swift
import SwiftUI

/// Today's two lines under the count. Fixed placeholders from the Today
/// boards until #125's picker gives the lines for the moment; this is the
/// one place Today asks for them.
enum TodayLines {
    static func title(isGoalMet: Bool) -> Text {
        isGoalMet
            ? Text("Well done!", tableName: "Today", comment: "Today, first line under the count once the goal is met.")
            : Text("Go ship!", tableName: "Today", comment: "Today, first line under the count before the goal is met.")
    }

    /// `nil` when the count has reached the goal but the goal isn't met yet,
    /// so there is no number of commits left to give.
    static func detail(count: Int, goal: Int, isGoalMet: Bool) -> Text? {
        if isGoalMet {
            return Text("Your apps are open for the rest of the day.", tableName: "Today",
                        comment: "Today, second line under the count once the goal is met.")
        }
        let remaining = goal - count
        guard remaining > 0 else { return nil }
        return Text("\(remaining) more commits and your apps unlock.", tableName: "Today",
                    comment: "Today, second line under the count before the goal is met: how many commits are left.")
    }
}

/// The two lines, as they sit on the fill.
struct TodayLinesView: View {
    let count: Int
    let goal: Int
    let isGoalMet: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            TodayLines.title(isGoalMet: isGoalMet)
                .shippedFont(.title)
                .foregroundStyle(.onBrand)
            if let detail = TodayLines.detail(count: count, goal: goal, isGoalMet: isGoalMet) {
                detail
                    .shippedFont(.lede)
                    .foregroundStyle(.onBrandSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
