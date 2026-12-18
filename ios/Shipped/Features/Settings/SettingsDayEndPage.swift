// SettingsDayEndPage.swift
import SwiftUI
import SharedKit

/// When the day ends, from the Day ends board: the chosen time large in
/// orange, with the times either side of it fading out. Drag up or down,
/// or tap a time, to choose; VoiceOver adjusts it with a swipe.
///
/// Saving re-decides which day "now" belongs to (`DayBoundary`), and the
/// store's lock run registers the day-end schedule again.
struct SettingsDayEndPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    /// Minutes after midnight being edited; `nil` until the page appears.
    @State private var draft: Int?

    var body: some View {
        let minutes = draft ?? model.settings.dayEnd.value.minutesAfterMidnight
        let dayEnd = DayEnd(minutesAfterMidnight: minutes) ?? model.settings.dayEnd.value
        let text = SettingsText(calendar: calendar, timeZone: model.timeZone, now: model.now)
        SettingsPageLayout(
            headline: Text("When does your day end?", tableName: "Settings", comment: "Day ends page: the headline."),
            lede: Text("Commits before this time count for the day before. Night owls, set it late.",
                       tableName: "Settings", comment: "Day ends page: the line under the headline."),
            locksAgain: model.settingLocksAgain(\.dayEnd, to: dayEnd),
            marker: "settings.page.dayEnd",
            done: { try model.setSetting(\.dayEnd, to: dayEnd) }
        ) {
            DayEndWheel(
                minutes: Binding(get: { minutes }, set: { draft = $0 }),
                options: DayEndOptions.all(including: model.settings.dayEnd.value.minutesAfterMidnight),
                time: { DayEnd(minutesAfterMidnight: $0).map(text.time) ?? "" }
            )
        }
        .onAppear { draft = draft ?? model.settings.dayEnd.value.minutesAfterMidnight }
    }

    /// The chosen time ("4:00 AM"), large.
    static func chosen(_ time: String) -> some View {
        Text(trackedNumber: time)
            .shippedFont(.numeral)
    }
}

/// The times the wheel offers: every half hour of the day, and the current
/// day end if it falls between them.
enum DayEndOptions {
    static let step = 30

    static func all(including current: Int) -> [Int] {
        var options = Array(stride(from: 0, to: 24 * 60, by: step))
        if !options.contains(current) {
            options.append(current)
            options.sort()
        }
        return options
    }
}

/// The chosen time and two either side, as on the board. The neighbours
/// are shortcuts for touch only; VoiceOver reads the wheel as one
/// adjustable element.
private struct DayEndWheel: View {
    @Binding var minutes: Int
    let options: [Int]
    let time: (Int) -> String

    /// How far a drag goes to move one time.
    @ScaledMetric(relativeTo: .title) private var dragStep: CGFloat = 44
    /// The drag under way: where it started, and how much of it has
    /// already been turned into steps. A drag the system cancels never
    /// ends, so a new start point starts the count again.
    @State private var drag: (origin: CGPoint, steps: Int)?

    var body: some View {
        let index = options.firstIndex(of: minutes) ?? 0
        VStack(alignment: .leading, spacing: Spacing.xs) {
            neighbour(index - 2, far: true)
            neighbour(index - 1, far: false)
            SettingsDayEndPage.chosen(time(minutes))
                .foregroundStyle(.brandText)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(.numericText())
                .accessibilityHidden(true)
            neighbour(index + 1, far: false)
            neighbour(index + 2, far: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .shippedAnimation(Motion.select, value: minutes)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    // Dragging up moves to later times, as a wheel turns.
                    let steps = Int((-value.translation.height / dragStep).rounded(.towardZero))
                    let taken = drag?.origin == value.startLocation ? drag?.steps ?? 0 : 0
                    guard steps != taken || drag?.origin != value.startLocation else { return }
                    move(by: steps - taken)
                    drag = (value.startLocation, steps)
                }
                .onEnded { _ in drag = nil }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Day ends", tableName: "Settings",
                                 comment: "Title of the page in Settings for when the day ends."))
        .accessibilityValue(Text(verbatim: time(minutes)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(by: 1)
            case .decrement: move(by: -1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("settings.dayEnd.value")
    }

    /// A time near the chosen one, quieter and smaller the further it is;
    /// tapping it chooses it. Wraps around midnight. Secondary text rather
    /// than faded primary, so the times keep their contrast.
    private func neighbour(_ index: Int, far: Bool) -> some View {
        let option = options[wrapped(index)]
        return Button {
            minutes = option
        } label: {
            Text(verbatim: time(option))
                .shippedFont(far ? .title3 : .title)
                .foregroundStyle(.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }

    private func move(by steps: Int) {
        guard steps != 0, let index = options.firstIndex(of: minutes) else { return }
        minutes = options[wrapped(index + steps)]
    }

    /// An index into `options`, wrapped around midnight.
    private func wrapped(_ index: Int) -> Int {
        (index % options.count + options.count) % options.count
    }
}

#if DEBUG
#Preview("4:00 AM") { SettingsDayEndPage().onFixture(.threeOfFive) }
#endif
