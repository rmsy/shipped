// BigCount.swift
// Today's big count ("3 of 5 commits") and the orange fill that rises
// behind it as commits arrive, from the Today and Today, goal met boards.
// Today (`FillStage`) and the previews both lay the fill out with
// `FillStageLayout`, so there is one fill.
import SwiftUI
import UIKit
import SharedKit

/// "3 of 5 commits": the count at display size, the rest beside it. On the
/// fill (`onFill`), it turns black.
struct BigCount: View {
    let count: Int
    let goal: Int
    var onFill: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: unitSpacing))
        layout {
            Text(trackedNumber: count.formatted(.number.locale(locale)))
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

    /// The gap before "of 5 commits". The board's 12 points start where the
    /// count's tracking ends, and on the board that tracking follows the last
    /// digit too, pulling the unit in by it. The count no longer tracks after
    /// its last digit (so the digit isn't cut off), so the gap takes that
    /// tracking (negative) itself, and the unit sits where the board has it.
    private var unitSpacing: CGFloat {
        let style = ShippedTextStyle.display
        let pointSize = style.pointSize(at: UIContentSizeCategory(dynamicTypeSize))
        return 12 + style.tracking(at: pointSize)
    }
}

/// The orange fill's height, from the board's formula. `FillStageLayout`
/// draws it.
enum GoalFill {
    /// The share of the height filled: up to 78% as commits arrive, all of
    /// it once the goal is met, and never less than 6% so the day's start
    /// still shows a sliver.
    static func fraction(count: Int, goal: Int) -> Double {
        guard goal > 0, count < goal else { return 1 }
        return max(0.06, Double(max(count, 0)) / Double(goal) * 0.78)
    }
}

/// Lays out the fill with the text it carries, from the Today and Today,
/// goal met boards. Its four subviews, in order: the fill, the header, the
/// count and the lines. The count stands on the fill's top edge and the
/// lines hang just under it, inside the fill. The edge rises with `level`, but never so
/// high that the count meets the header, nor so low that the lines leave
/// the bottom, so text is always on the colour it was made for. Once the
/// goal is met the fill grows to cover the whole screen (`cover` 1).
struct FillStageLayout: Layout {
    /// The share of the height under the edge.
    var level: Double
    /// 0 while counting, 1 once the fill covers the screen.
    var cover: Double
    /// The least height to fill: the visible area.
    var minHeight: CGFloat
    /// How far the fill reaches past the top and bottom, into the safe area.
    var overscan: EdgeInsets

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(level, cover) }
        set {
            level = newValue.first
            cover = newValue.second
        }
    }

    /// Where the edge sits, measured down from the top. Pure, for the tests.
    static func edge(level: Double, height: CGFloat, header: CGFloat, count: CGFloat, lines: CGFloat) -> CGFloat {
        let wanted = height * (1 - level)
        let highest = header + count
        let lowest = max(height - lines, highest)
        return min(max(wanted, highest), lowest)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let needed = heights(width: width, subviews).reduce(0, +)
        return CGSize(width: width, height: max(minHeight, needed))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 4 else { return }
        let width = bounds.width
        let measured = heights(width: width, subviews)
        let header = measured[0], count = measured[1], lines = measured[2]
        let edge = bounds.minY + Self.edge(level: level, height: bounds.height, header: header,
                                           count: count, lines: lines)

        subviews[1].place(at: bounds.origin, anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: header))
        subviews[2].place(at: CGPoint(x: bounds.minX, y: edge), anchor: .bottomLeading,
                          proposal: ProposedViewSize(width: width, height: count))
        subviews[3].place(at: CGPoint(x: bounds.minX, y: edge), anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: lines))

        let screenTop = bounds.minY - overscan.top
        let fillTop = edge + (screenTop - edge) * cover
        let fillBottom = bounds.maxY + overscan.bottom
        subviews[0].place(
            at: CGPoint(x: bounds.minX - overscan.leading, y: fillTop),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: width + overscan.leading + overscan.trailing,
                                       height: max(0, fillBottom - fillTop))
        )
    }

    /// The header's, count's and lines' heights at `width`.
    private func heights(width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        subviews.dropFirst().map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }
}

#if DEBUG
struct BigCountPreview: View {
    @State private var count = 3
    private let goal = 5

    var body: some View {
        let met = count >= goal
        // As Today does: once met, the text rests 40% up and the fill covers.
        let level = met ? 0.4 : GoalFill.fraction(count: count, goal: goal)
        let cover: Double = met ? 1 : 0
        FillStageLayout(level: level, cover: cover, minHeight: 640, overscan: EdgeInsets()) {
            Rectangle()
                .fill(.brand)
                .accessibilityHidden(true)
            StreakCount(days: met ? 14 : 13, onFill: met)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top], Spacing.screen)
            BigCount(count: count, goal: goal, onFill: met)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
            Button {
                count = met ? 0 : count + 1
            } label: {
                Text(verbatim: "Add a commit")
            }
            .buttonStyle(.shippedSecondary)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
        }
        .shippedAnimation(Motion.fill, value: [level, cover])
    }
}

#Preview("Light") { DesignSystemPreview(.light) { BigCountPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { BigCountPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { BigCountPreview() } }
#endif
