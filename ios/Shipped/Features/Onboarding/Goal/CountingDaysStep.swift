// CountingDaysStep.swift
import SwiftUI
import SharedKit

/// Step 8, which days count: Monday to Friday to start. Tap a day, or swipe
/// across several; the last one on stays on. Continue saves the days to
/// the synced settings.
struct CountingDaysStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingSurface) private var surface

    /// The days being picked; nil until one changes.
    @State private var picked: CountingDays?

    var body: some View {
        let days = picked ?? model.settings.countingDays.value
        SetupScaffold(title: Text("Which days count?", tableName: "OnboardingGoal",
                                  comment: "Which days count step's headline.")) { size in
            Text("Your apps lock on these days. Days off are part of the plan, and your streak skips them.",
                 tableName: "OnboardingGoal", comment: "Which days count step: the line under the headline.")
                .shippedFont(.lede)
                .foregroundStyle(surface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Spacing.m)
            Spacer(minLength: Spacing.l)
            WeekPicker(counting: Binding(get: { days }, set: { picked = $0 }),
                       width: min(size.width - 2 * Spacing.screen, WeekPicker.widest))
            Spacer(minLength: Spacing.l)
            WeekSummary(count: days.days.count)
        } buttons: {
            Button { save(days) } label: {
                Text("Continue", tableName: "OnboardingGoal",
                     comment: "Daily goal and Which days count steps: saves the choice and goes on.")
            }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("onboarding.continue")
        }
        .haptic(.selection, trigger: days)
    }

    /// Always stamped now, Monday to Friday left as they were included, as
    /// the goal is. If they can't be saved, the step stays and Continue
    /// tries again.
    private func save(_ days: CountingDays) {
        do {
            try model.changeSettings { settings, now in settings.countingDays = Stamped(days, changedAt: now) }
        } catch { return }
        onboarding.finish()
    }
}

/// A round button per day in the locale's order, under dots that stand tall
/// for a day that counts and lie flat for a day off. At accessibility text
/// sizes the buttons grow, four to a row, and the dots make way.
private struct WeekPicker: View {
    @Binding var counting: CountingDays
    let width: CGFloat

    @Environment(\.calendar) private var calendar
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var ripple: DotRipple?
    /// The swipe under way. Once it has left the day it started on, that
    /// day's button ignores the finger's lift.
    @State private var swipe: (start: CGPoint, sweep: WeekSweep)?
    /// Set while a finger swipes; SwiftUI resets it when the page's scroll
    /// takes the swipe over too.
    @GestureState private var isSwiping = false

    /// As wide as the largest iPhone has room for, so on an iPad the dots
    /// leave the buttons on the page.
    static let widest: CGFloat = 400
    /// Four to a row fit on the narrowest iPhone.
    private static let largeButton: CGFloat = 64

    var body: some View {
        let week = SettingsSummary.week(firstWeekday: calendar.firstWeekday)
        if dynamicTypeSize.isAccessibilitySize {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.largeButton), spacing: Spacing.s), count: 4),
                      alignment: .leading, spacing: Spacing.s) {
                ForEach(week, id: \.self) { button($0, size: Self.largeButton, bar: nil) }
            }
        } else {
            // Left to right, as the dots are drawn, whichever way the
            // language reads.
            row(layoutDirection == .rightToLeft ? week.reversed() : week)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func row(_ week: [Weekday]) -> some View {
        VStack(spacing: Spacing.xl) {
            dots(week)
            HStack(spacing: 0) {
                ForEach(Array(week.enumerated()), id: \.element) { index, day in
                    if index > 0 { Spacer(minLength: 0) }
                    button(day, size: Size.minimumHitTarget, bar: index)
                }
            }
            .simultaneousGesture(swiping(week))
            .onChange(of: isSwiping) { _, isSwiping in
                // After the button under the finger has heard it lift.
                if !isSwiping { Task { @MainActor in swipe = nil } }
            }
        }
        .frame(width: width)
    }

    /// The dots, scaled so each bar stands over its button.
    private func dots(_ week: [Weekday]) -> some View {
        let span = DotLayouts.weekCenter(6) - DotLayouts.weekCenter(0)
        let scale = max(0, width - Size.minimumHitTarget) / span
        let shape = DotShape.week(days: week.map(counting.days.contains))
        let height = shape.referenceHeight * scale
        return Color.clear
            .frame(height: height)
            .overlay {
                DotField(shape: shape, tint: .brand, ripple: ripple)
                    .frame(width: DotLayouts.referenceWidth * scale, height: height)
            }
    }

    /// `bar` is the day's place in the dots, if they show.
    private func button(_ day: Weekday, size: CGFloat, bar: Int?) -> some View {
        let isOn = counting.days.contains(day)
        return Button {
            if swipe?.sweep.hasMoved != true { toggle([day], bar: bar) }
        } label: {
            Text(verbatim: SettingsSummary.name(of: day, in: calendar.veryShortStandaloneWeekdaySymbols))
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
        .disabled(isOn && counting.days.count == 1)
        .accessibilityLabel(Text(verbatim: SettingsSummary.name(of: day, in: calendar.standaloneWeekdaySymbols)))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("days.\(day.rawValue)")
        .shippedAnimation(Motion.colorChange, value: isOn)
    }

    private func toggle(_ changed: [Weekday], bar: Int?) {
        counting = changed.reduce(counting) { CountingDaysRules.toggled($1, in: $0) }
        if let bar { ripple = .day(bar) }
    }

    /// Swiping turns each day the finger reaches on or off once.
    private func swiping(_ week: [Weekday]) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($isSwiping) { _, isSwiping, _ in isSwiping = true }
            .onChanged { value in
                func index(_ point: CGPoint) -> Int {
                    WeekSweep.index(at: point.x, width: width, size: Size.minimumHitTarget)
                }
                if swipe?.start != value.startLocation {
                    swipe = (value.startLocation, WeekSweep(from: index(value.startLocation)))
                }
                // Off the row, as when scrolling the page, nothing changes.
                guard (-Spacing.m...Size.minimumHitTarget + Spacing.m).contains(value.location.y),
                      let reached = swipe?.sweep.move(to: index(value.location)), let last = reached.last else { return }
                toggle(reached.map { week[$0] }, bar: last)
            }
    }
}

/// "5 days a week", and how many are off.
private struct WeekSummary: View {
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(trackedNumber: String(localized: "\(count) days a week", table: "OnboardingGoal",
                                       comment: "Which days count step: how many days count, as '5 days a week'."))
                .shippedFont(.stat)
                .foregroundStyle(.textPrimary)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: Double(count)))
            off
                .shippedFont(.rowValue)
                .foregroundStyle(.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .shippedAnimation(Motion.pop, value: count)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("days.summary")
    }

    private var off: Text {
        count == 7
            ? Text("No days off.", tableName: "OnboardingGoal", comment: "Which days count step: when every day counts.")
            : Text("\(7 - count) days off.", tableName: "OnboardingGoal",
                   comment: "Which days count step: how many days are off, as '2 days off.'")
    }
}

#if DEBUG
#Preview("Which days count") {
    OnboardingStepHost(.countingDays).onFixture(.notSetUp, inNavigationStack: false)
}
#endif
