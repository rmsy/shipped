// StreakCount.swift
// The streak beside its flame, top right on Today and Day off. On the
// screen's background the flame is orange; on the fill (goal met) it turns
// black and the number with it. The flame's inner tongue is cut out, so the
// background shows through it, as on the board.
import SwiftUI
import SharedKit

struct StreakCount: View {
    let days: Int
    var onFill: Bool = false

    @ScaledMetric(relativeTo: .headline) private var flameHeight = Size.flameHeight

    var body: some View {
        HStack(spacing: 5) {
            FlameMark(onFill ? Color.onBrand : Color.brand)
                .frame(height: flameHeight)
            Text(days, format: .number)
                .shippedFont(.emphasis)
                .foregroundStyle(onFill ? Color.onBrand : Color.textPrimary)
        }
        .fixedSize()
        .shippedAnimation(Motion.colorChange, value: onFill)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(days)-day streak", tableName: "DesignSystem", comment: "VoiceOver: the streak beside its flame."))
    }
}

#if DEBUG
struct StreakCountPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            StreakCount(days: 13)
            StreakCount(days: 14, onFill: true)
                .padding(Spacing.m)
                .background(.brand)
            StreakCount(days: 365)
        }
    }
}

#Preview("Light") { DesignSystemPreview(.light) { StreakCountPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { StreakCountPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { StreakCountPreview() } }
#endif
