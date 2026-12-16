// BigCount.swift
// Today's big count ("3 of 5 commits") and the orange fill that rises
// behind it as commits arrive, from the Today and Today, goal met boards.
import SwiftUI
import SharedKit

/// "3 of 5 commits": the count at display size, the rest beside it. On the
/// fill (`onFill`), it turns black.
struct BigCount: View {
    let count: Int
    let goal: Int
    var onFill: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 12))
        layout {
            Text(count, format: .number)
                .shippedFont(.display)
                .lineLimit(1)
                .minimumScaleFactor(0.3)
            Text("of \(goal) commits", tableName: "DesignSystem", comment: "Beside the big count on Today: '3' of 5 commits.")
                .shippedFont(.countUnit)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(onFill ? Color.onBrand : Color.textPrimary)
        .shippedAnimation(Motion.colorChange, value: onFill)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(count) of \(goal) commits", tableName: "DesignSystem", comment: "VoiceOver: today's count against the goal."))
    }
}

/// The orange that fills the screen from the bottom: up to 78% of the
/// height as commits arrive, all of it once the goal is met, and never
/// less than 6% so the day's start still shows a sliver.
struct GoalFill: View {
    let count: Int
    let goal: Int

    /// The share of the height filled, from the board's formula.
    static func fraction(count: Int, goal: Int) -> Double {
        guard goal > 0, count < goal else { return 1 }
        return max(0.06, Double(max(count, 0)) / Double(goal) * 0.78)
    }

    var body: some View {
        let fraction = Self.fraction(count: count, goal: goal)
        GeometryReader { proxy in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(.brand)
                    .frame(height: proxy.size.height * fraction)
            }
        }
        .shippedAnimation(Motion.fill, value: fraction)
        .accessibilityHidden(true)
    }
}

#if DEBUG
struct BigCountPreview: View {
    @State private var count = 3
    private let goal = 5

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            GoalFill(count: count, goal: goal)
            VStack(alignment: .leading) {
                StreakCount(days: count >= goal ? 14 : 13, onFill: count >= goal)
                Spacer()
                BigCount(count: count, goal: goal, onFill: count >= goal)
                Button {
                    count = count >= goal ? 0 : count + 1
                } label: {
                    Text(verbatim: "Add a commit")
                }
                .buttonStyle(.shippedSecondary)
            }
            .padding(Spacing.screen)
        }
        .frame(height: 640)
    }
}

#Preview("Light") { DesignSystemPreview(.light) { BigCountPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { BigCountPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { BigCountPreview() } }
#endif
