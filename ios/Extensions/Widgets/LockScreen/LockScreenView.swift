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
        case .accessoryCircular:
            LockScreenCircular(model: entry.model)
        case .accessoryInline:
            LockScreenInline(model: entry.model)
        default:
            LockScreenRectangular(model: entry.model)
        }
    }
}

/// The ring, from the Lock Screen board: today's commits in the middle,
/// filling toward the goal and full once it is met. Without a goal to show,
/// the commit-grid mark, with "Day off" under it on a day off.
struct LockScreenCircular: View {
    let model: WidgetModel?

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
        } else if case .dayOff = model?.state {
            LockScreenMark(isDayOff: true)
        } else {
            LockScreenMark(isDayOff: false)
        }
    }
}

/// The circle's commit-grid mark, alone or over "Day off". The circle's
/// size is fixed, so the mark and the words stop growing at xxxLarge, the
/// largest size at which both stay inside it, as the Home Screen widgets'
/// text does. The ring's count has its own limit (`ringNumber`).
struct LockScreenMark: View {
    let isDayOff: Bool

    /// The largest text size the mark lays out at.
    static var largestTypeSize: DynamicTypeSize { .xxxLarge }

    var body: some View {
        Face(isDayOff: isDayOff)
            .dynamicTypeSize(...Self.largestTypeSize)
    }

    /// Reads the capped text size: a scaled metric follows the size of the
    /// view that declares it.
    private struct Face: View {
        let isDayOff: Bool
        @ScaledMetric(relativeTo: .title3) private var markSide: CGFloat = 26
        @ScaledMetric(relativeTo: .caption2) private var smallMarkSide: CGFloat = 16

        var body: some View {
            ZStack {
                AccessoryWidgetBackground()
                if isDayOff {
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
/// "Shipped" line goes, to leave the room to the numbers. The rectangle's
/// size is fixed, so the text stops growing at accessibility1, the largest
/// size at which both lines still fit.
struct LockScreenRectangular: View {
    let model: WidgetModel?

    /// The largest text size the rectangle lays out at.
    static var largestTypeSize: DynamicTypeSize { .accessibility1 }

    var body: some View {
        Lines(model: model)
            .dynamicTypeSize(...Self.largestTypeSize)
    }

    /// Reads the capped text size, as `LockScreenMark.Face` does.
    private struct Lines: View {
        let model: WidgetModel?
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
