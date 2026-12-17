// PassLiveActivity.swift
import ActivityKit
import SwiftUI
import WidgetKit
import SharedKit

/// The emergency pass on the Lock Screen and in the Dynamic Island (#101):
/// the commit-grid mark, the time left and when apps lock again. The app
/// starts it on the device that used the pass; it never updates, because
/// the countdown and the bar are timers the system draws. Once the pass's
/// end passes, the activity is stale and says the pass ended, until the
/// app ends it.
struct PassLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PassActivityAttributes.self) { context in
            PassLockScreenView(state: context.state, isStale: context.isStale)
                .activitySystemActionForegroundColor(ShippedColor.textPrimary.color)
        } dynamicIsland: { context in
            let state = context.state
            let ended = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PassMarkTile(side: 40)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PassCountdown(state: state, ended: ended)
                        .font(.title.weight(.heavy))
                        .frame(maxWidth: 120, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        PassLines(state: state, ended: ended)
                        PassBar(state: state, ended: ended)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                PassMarkTile(side: 20)
            } compactTrailing: {
                PassCountdown(state: state, ended: ended)
                    .font(.body.weight(.bold))
                    .frame(maxWidth: 52, alignment: .trailing)
            } minimal: {
                GridMarkView(ShippedColor.brand.color)
                    .frame(width: 14, height: 14)
            }
            .keylineTint(ShippedColor.brand.color)
        }
    }
}

/// The Lock Screen's card, from the "Emergency pass in use" board: the mark
/// on its orange tile, "Emergency pass" and when apps lock again, the time
/// left in orange, and a bar that empties as the hour runs out.
struct PassLockScreenView: View {
    let state: PassActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PassMarkTile(side: 40)
                PassLines(state: state, ended: isStale)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PassCountdown(state: state, ended: isStale)
                    .font(.largeTitle.weight(.heavy))
                    .frame(maxWidth: 130, alignment: .trailing)
            }
            PassBar(state: state, ended: isStale)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
    }
}

/// "Emergency pass", then when apps lock again, or that the pass ended.
/// VoiceOver reads the two as one line.
private struct PassLines: View {
    let state: PassActivityAttributes.ContentState
    let ended: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PassActivityCopy.title
                .font(.headline)
                .foregroundStyle(ShippedColor.textPrimary.color)
            (ended ? PassActivityCopy.ended : PassActivityCopy.locksAgain(at: state.endsAt))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ShippedColor.textSecondary.color)
        }
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}

/// The time left, counting down to 0:00, in orange.
private struct PassCountdown: View {
    let state: PassActivityAttributes.ContentState
    let ended: Bool

    var body: some View {
        Group {
            if ended {
                Text(Duration.zero, format: .time(pattern: .minuteSecond))
            } else {
                Text(timerInterval: state.interval, countsDown: true)
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(ShippedColor.brandText.color)
    }
}

/// The hour as a bar that empties as it runs out.
private struct PassBar: View {
    let state: PassActivityAttributes.ContentState
    let ended: Bool

    var body: some View {
        Group {
            if ended {
                ProgressView(value: 0)
            } else {
                ProgressView(timerInterval: state.interval, countsDown: true) { EmptyView() } currentValueLabel: {
                    EmptyView()
                }
            }
        }
        .progressViewStyle(.linear)
        .tint(ShippedColor.brand.color)
        .accessibilityHidden(true)
    }
}

/// The commit-grid mark in black on an orange tile.
private struct PassMarkTile: View {
    let side: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: side * 11 / 40, style: .continuous)
            .fill(ShippedColor.brand.color)
            .frame(width: side, height: side)
            .overlay {
                GridMarkView(ShippedColor.onBrand.color)
                    .padding(side * 9 / 40)
            }
            .accessibilityHidden(true)
    }
}

/// Every string the Live Activity shows or VoiceOver reads, from
/// `PassLiveActivity.xcstrings`. All of it is a placeholder until Isaac
/// approves it (#129).
enum PassActivityCopy {
    private static let table = "PassLiveActivity"

    static var title: Text {
        Text("Emergency pass", tableName: table, comment: "Live Activity: the emergency pass is running.")
    }

    static func locksAgain(at time: Date) -> Text {
        let clock = Text(time, style: .time)
        return Text("Apps lock again at \(clock)", tableName: table,
                    comment: "Live Activity: when the pass ends and apps lock again, as in “Apps lock again at 3:34 PM”.")
    }

    static var ended: Text {
        Text("Pass ended", tableName: table, comment: "Live Activity: the pass's hour is over.")
    }
}

#if DEBUG
private let previewState = PassActivityAttributes.ContentState(
    startedAt: .now.addingTimeInterval(-13 * 60), endsAt: .now.addingTimeInterval(47 * 60)
)

#Preview("Lock Screen", as: .content, using: PassActivityAttributes()) {
    PassLiveActivity()
} contentStates: {
    previewState
}

#Preview("Dynamic Island compact", as: .dynamicIsland(.compact), using: PassActivityAttributes()) {
    PassLiveActivity()
} contentStates: {
    previewState
}

#Preview("Dynamic Island expanded", as: .dynamicIsland(.expanded), using: PassActivityAttributes()) {
    PassLiveActivity()
} contentStates: {
    previewState
}

#Preview("Dynamic Island minimal", as: .dynamicIsland(.minimal), using: PassActivityAttributes()) {
    PassLiveActivity()
} contentStates: {
    previewState
}
#endif
