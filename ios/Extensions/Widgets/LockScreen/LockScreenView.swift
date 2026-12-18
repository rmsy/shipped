// LockScreenView.swift
import SwiftUI
import WidgetKit
import SharedKit

/// The Lock Screen widget in each of its three sizes. The Lock Screen draws
/// it in one tint, so it is drawn in `.primary` and `.secondary` only; the
/// count and the ring take the accent where iOS tints widgets. Always-on
/// dims it by itself. VoiceOver reads each size as one sentence.
struct LockScreenView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LockScreenEntry

    var body: some View {
        face
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LockScreenCopy.sentence(entry.model))
            .widgetURL(WidgetLink.today)
            .containerBackground(for: .widget) { Color.clear }
    }

    @ViewBuilder private var face: some View {
        switch family {
        // Each size is fixed, so its text and marks stop growing where they
        // still fit, as the Home Screen widgets' do. Set out here, since a
        // scaled metric follows the size of the view that declares it.
        case .accessoryCircular:
            LockScreenCircular(model: entry.model)
                .dynamicTypeSize(...LockScreenCircular.largestTypeSize)
        case .accessoryInline:
            LockScreenInline(model: entry.model)
        default:
            LockScreenRectangular(model: entry.model)
                .dynamicTypeSize(...LockScreenRectangular.largestTypeSize)
        }
    }
}

/// The ring, from the Lock Screen board: today's commits in the middle,
/// filling toward the goal and full once it is met. Without a goal to show,
/// the commit-grid mark, with "Day off" under it on a day off.
struct LockScreenCircular: View {
    let model: WidgetModel?

    /// The largest text size the circle lays out at: past it, the mark and
    /// "Day off" spill out of the circle. The ring's count stops growing
    /// before it (`ringNumber`).
    static var largestTypeSize: DynamicTypeSize { .xxxLarge }

    @ScaledMetric(relativeTo: .title3) private var markSide: CGFloat = 26
    @ScaledMetric(relativeTo: .caption2) private var smallMarkSide: CGFloat = 16

    var body: some View {
        if let model, case .counting(let counted, _) = model.state {
            Gauge(value: model.fractionOfGoal ?? 0) {
                LockScreenCopy.appName
            } currentValueLabel: {
                Text(counted, format: .number)
                    .shippedFont(.ringNumber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
        } else {
            ZStack {
                AccessoryWidgetBackground()
                if case .dayOff = model?.state {
                    VStack(spacing: 2) {
                        GridMarkView(.primary)
                            .frame(width: smallMarkSide, height: smallMarkSide)
                        WidgetCopy.dayOff
                            .shippedFont(.axisLabel)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .padding(.horizontal, 4)
                } else {
                    GridMarkView(.primary)
                        .frame(width: markSide, height: markSide)
                }
            }
            .widgetAccentable()
        }
    }
}

/// The board's rectangle: "Shipped" with the mark, then the count of the
/// goal, then what's left or the streak. At accessibility text sizes the
/// "Shipped" line goes, to leave the room to the numbers.
struct LockScreenRectangular: View {
    let model: WidgetModel?

    /// The largest text size the rectangle lays out at: the largest at
    /// which both lines still fit, once the "Shipped" line has gone.
    static var largestTypeSize: DynamicTypeSize { .accessibility1 }

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var markSide: CGFloat = 11

    var body: some View {
        let lines = LockScreenCopy.rectangular(model)
        VStack(alignment: .leading, spacing: 0) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: 4) {
                    GridMarkView(.primary)
                        .frame(width: markSide, height: markSide)
                    LockScreenCopy.appName
                }
                .shippedFont(.widgetLabel)
                .foregroundStyle(.secondary)
            }
            lines.primary
                .shippedFont(.widgetLine)
                .lineLimit(lines.secondary == nil ? 2 : 1)
                .widgetAccentable()
            if let secondary = lines.secondary {
                secondary
                    .shippedFont(.widgetDetail)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// One line beside the date, above the clock. The Lock Screen draws only
/// text and a symbol there; the symbol is SF Symbols' 3 by 3 grid, the
/// closest to the commit-grid mark.
struct LockScreenInline: View {
    let model: WidgetModel?

    var body: some View {
        Label {
            LockScreenCopy.inline(model)
        } icon: {
            Image(systemName: "square.grid.3x3.fill")
        }
    }
}
