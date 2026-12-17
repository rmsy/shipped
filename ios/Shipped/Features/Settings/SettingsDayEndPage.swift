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
    @Environment(Router.self) private var router
    /// Minutes after midnight being edited; `nil` until the page appears.
    /// Whether the last Done failed to save.
    @State private var saveFailed = false
    @State private var draft: Int?

    var body: some View {
        let minutes = draft ?? model.settings.dayEnd.value.minutesAfterMidnight
        SettingsPageLayout(
            headline: Text("When does your day end?", tableName: "Settings", comment: "Day ends page: the headline."),
            lede: Text("Commits before this time count for the day before. Night owls, set it late.",
                       tableName: "Settings", comment: "Day ends page: the line under the headline."),
            locksAgain: locksAgain(minutes),
            saveFailed: saveFailed,
            marker: "settings.page.dayEnd",
            done: { save(minutes) }
        ) {
            DayEndWheel(
                minutes: Binding(get: { minutes }, set: { draft = $0 }),
                options: DayEndOptions.all(including: model.settings.dayEnd.value.minutesAfterMidnight),
                time: { label(for: $0) }
            )
        }
        .onAppear { draft = draft ?? model.settings.dayEnd.value.minutesAfterMidnight }
    }

    private func label(for minutes: Int) -> String {
        guard let dayEnd = DayEnd(minutesAfterMidnight: minutes) else { return "" }
        let date = SettingsSummary.time(of: dayEnd, near: model.now, timeZone: model.timeZone)
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: model.timeZone))
    }

    private func locksAgain(_ minutes: Int) -> Bool {
        guard let dayEnd = DayEnd(minutesAfterMidnight: minutes), dayEnd != model.settings.dayEnd.value else {
            return false
        }
        var changed = model.settings
        changed.dayEnd.value = dayEnd
        return SettingsLockCheck.locksAgain(from: model.settings, to: changed, snapshot: model.snapshot,
                                            now: model.now, timeZone: model.timeZone)
    }

    private func save(_ minutes: Int) {
        do {
            if let dayEnd = DayEnd(minutesAfterMidnight: minutes), dayEnd != model.settings.dayEnd.value {
                try model.changeSettings { settings, now in
                    settings.dayEnd = Stamped(dayEnd, changedAt: now)
                }
            }
            router.dismiss()
        } catch {
            saveFailed = true
        }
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
            neighbour(index - 2, opacity: 0.15)
            neighbour(index - 1, opacity: 0.3)
            Text(verbatim: time(minutes))
                .shippedFont(.numeral)
                .foregroundStyle(.brandText)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(.numericText())
                .accessibilityHidden(true)
            neighbour(index + 1, opacity: 0.3)
            neighbour(index + 2, opacity: 0.15)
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

    /// A time near the chosen one, faded; tapping it chooses it. Wraps
    /// around midnight.
    private func neighbour(_ index: Int, opacity: Double) -> some View {
        let option = options[((index % options.count) + options.count) % options.count]
        return Button {
            minutes = option
        } label: {
            Text(verbatim: time(option))
                .shippedFont(.title)
                .foregroundStyle(.textPrimary)
                .opacity(opacity)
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
        let next = ((index + steps) % options.count + options.count) % options.count
        minutes = options[next]
    }
}

#if DEBUG
#Preview("4:00 AM") { SettingsDayEndPage().onFixture(.threeOfFive) }
#endif
