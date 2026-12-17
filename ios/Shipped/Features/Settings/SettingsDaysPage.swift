// SettingsDaysPage.swift
import SwiftUI
import SharedKit

/// Which days count, from the Days board: a round button per day, in the
/// locale's week order, then how many days that makes. The last day on
/// can't be turned off.
struct SettingsDaysPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// The days being edited; `nil` until the page first appears.
    /// Whether the last Done failed to save.
    @State private var saveFailed = false
    @State private var draft: Set<Weekday>?

    var body: some View {
        let days = draft ?? model.settings.countingDays.value.days
        SettingsPageLayout(
            headline: Text("Which days count?", tableName: "Settings", comment: "Days page: the headline."),
            lede: Text("Your apps lock on these days. Days off are part of the plan, and your streak skips them.",
                       tableName: "Settings", comment: "Days page: the line under the headline."),
            locksAgain: locksAgain(days),
            saveFailed: saveFailed,
            marker: "settings.page.days",
            done: { save(days) }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                DayButtons(days: Binding(get: { days }, set: { draft = $0 }))
                Text("\(days.count) days a week", tableName: "Settings",
                     comment: "Days page: how many days count, as '5 days a week'.")
                    .shippedFont(.stat)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Spacing.xl)
                daysOff(7 - days.count)
                    .shippedFont(.rowValue)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Spacing.xxs)
            }
            .accessibilityElement(children: .contain)
        }
        .onAppear { draft = draft ?? model.settings.countingDays.value.days }
    }

    private func daysOff(_ count: Int) -> Text {
        count == 0
            ? Text("No days off.", tableName: "Settings", comment: "Days page: when every day counts.")
            : Text("\(count) days off.", tableName: "Settings",
                   comment: "Days page: how many days are days off, as '2 days off.'")
    }

    private func locksAgain(_ days: Set<Weekday>) -> Bool {
        guard let counting = CountingDays(days), counting != model.settings.countingDays.value else { return false }
        var changed = model.settings
        changed.countingDays.value = counting
        return SettingsLockCheck.locksAgain(from: model.settings, to: changed, snapshot: model.snapshot,
                                            now: model.now, timeZone: model.timeZone)
    }

    private func save(_ days: Set<Weekday>) {
        do {
            if let counting = CountingDays(days), counting != model.settings.countingDays.value {
                try model.changeSettings { settings, now in
                    settings.countingDays = Stamped(counting, changedAt: now)
                }
            }
            router.dismiss()
        } catch {
            saveFailed = true
        }
    }
}

/// A round button per day: filled when the day counts, an outline when
/// it's a day off. Seven in a row, or four to a row when the text is too
/// large for one.
private struct DayButtons: View {
    @Binding var days: Set<Weekday>

    @Environment(\.calendar) private var calendar
    @ScaledMetric(relativeTo: .headline) private var scaledSize: CGFloat = Size.minimumHitTarget

    /// Each button's diameter: it grows with the text, up to the size four
    /// to a row still fit on the narrowest iPhone.
    private var size: CGFloat { min(scaledSize, Self.largest) }
    static let largest: CGFloat = 72

    var body: some View {
        let week = SettingsSummary.week(firstWeekday: calendar.firstWeekday)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(week.enumerated()), id: \.element) { index, day in
                    if index > 0 { Spacer(minLength: Spacing.xxs) }
                    button(day)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: Spacing.s), count: 4),
                      alignment: .leading, spacing: Spacing.s) {
                ForEach(week, id: \.self) { button($0) }
            }
        }
    }

    private func button(_ day: Weekday) -> some View {
        let isOn = days.contains(day)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let names = calendar.standaloneWeekdaySymbols
        let index = SettingsSummary.symbolIndex(day)
        return Button {
            if isOn { days.remove(day) } else { days.insert(day) }
        } label: {
            Text(verbatim: symbols.indices.contains(index) ? symbols[index] : "")
                .shippedFont(.eyebrow)
                .foregroundStyle(isOn ? Color.onBrand : Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: size, height: size)
                .background {
                    Circle().fill(isOn ? Color.brand : Color.clear)
                    Circle().strokeBorder(isOn ? Color.brand : Color.textSecondary, lineWidth: 2.5)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // The last day on stays on: at least one day counts.
        .disabled(isOn && days.count == 1)
        .accessibilityLabel(Text(verbatim: names.indices.contains(index) ? names[index] : ""))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("settings.day.\(day.rawValue)")
        .shippedAnimation(Motion.colorChange, value: isOn)
    }
}

#if DEBUG
#Preview("Weekdays") { SettingsDaysPage().onFixture(.threeOfFive) }
#endif
