// DailyGoalStep.swift
import SwiftUI
import SharedKit

/// Step 6, the daily goal: drag the number to pick commits a day, 5 to
/// start, over the user's last 28 days and how many of them would have met
/// it. Without those days (GitHub was slow, or there were no commits) the
/// step is the number alone. Continue saves the goal to the synced
/// settings.
struct DailyGoalStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingSurface) private var surface
    @Environment(\.goalHistory) private var ownHistory

    /// Where the dial is; nil until it is first moved.
    @State private var moved: Double?

    var body: some View {
        let history = ownHistory ?? model.goalHistory
        let position = moved ?? Double(GoalStepRules.initialGoal(model.settings.goal))
        let goal = GoalDialMath.goal(at: position)
        let dial = Binding(get: { position }, set: { moved = $0 })
        OnboardingScaffold { size in
            let scale = GoalPageScale.scale(for: size)
            let showsHistory = history.days != nil || history.isReading
            VStack(spacing: 0) {
                // Alone, the number sits in the middle.
                if !showsHistory { Spacer(minLength: 0) }
                Text("I’ll ship", tableName: "OnboardingGoal",
                     comment: "Daily goal step: above the large number, as 'I’ll ship 5 commits a day'.")
                    .shippedFont(.title)
                    .foregroundStyle(surface.primaryText)
                    .accessibilityAddTraits(.isHeader)
                GoalDial(position: dial, scale: scale)
                if showsHistory {
                    Spacer(minLength: Spacing.l)
                    // Space is kept while the days are read, so the number
                    // doesn't move under a finger when they come.
                    ZStack(alignment: .top) {
                        GoalHistoryView.placeholder(scale: scale)
                        if let days = history.days {
                            GoalHistoryView(days: days, position: dial, scale: scale)
                                .shippedTransition(.rise)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .shippedAnimation(Motion.rise, value: history.days)
            .shippedAnimation(Motion.rise, value: showsHistory)
        } buttons: {
            Button { save(goal) } label: {
                Text("Continue", tableName: "OnboardingGoal",
                     comment: "Daily goal and Which days count steps: saves the choice and goes on.")
            }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("onboarding.continue")
        }
        .haptic(.selection, trigger: goal)
        .onAppear { history.read() }
    }

    /// Always stamped now, the goal it started on included: it is the
    /// user's own choice, and wins over another device's default. If it
    /// can't be saved, the step stays and Continue tries again.
    private func save(_ goal: Int) {
        do {
            try model.changeSettings { settings, now in settings.goal = Stamped(goal, changedAt: now) }
        } catch { return }
        onboarding.finish()
    }
}

/// The number with its neighbours, the goal in words and how hard it is.
/// Drag it sideways, or tap a neighbour. VoiceOver reads it as one
/// adjustable element.
private struct GoalDial: View {
    @Binding var position: Double
    let scale: CGFloat

    /// The drag under way: where the dial was, and whether it is sideways.
    /// An upward one is left to the page's scrolling.
    @State private var drag: (origin: CGPoint, start: Double, isSideways: Bool)?
    /// Set while a finger drags; SwiftUI resets it when the page's scroll
    /// takes the drag over too.
    @GestureState private var isDragging = false
    @State private var width: CGFloat = 0

    private var goal: Int { GoalDialMath.goal(at: position) }

    var body: some View {
        VStack(spacing: 0) {
            GoalDialNumbers(position: position, scale: scale)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) {
                    move(to: GoalDialMath.goal(tappedAt: $0.x - width / 2, from: goal, scale: scale))
                }
                .simultaneousGesture(dragging)
                // The neighbours reach the screen's edges.
                .padding(.horizontal, -Spacing.screen)
            Text(verbatim: Self.unit(goal))
                .shippedFont(.title)
                .foregroundStyle(.textPrimary)
            LevelLabel(level: GoalLevel(goal: goal))
                .padding(.top, Spacing.s)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Daily goal", tableName: "OnboardingGoal",
                                 comment: "Daily goal step: VoiceOver's name for the number that is dragged."))
        .accessibilityValue(Text("\(Self.words(goal)), \(LevelLabel.name(GoalLevel(goal: goal)))",
                                 tableName: "OnboardingGoal",
                                 comment: "Daily goal step: VoiceOver's value for the number, as '5 commits a day, Serious'."))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(to: goal + 1)
            case .decrement: move(to: goal - 1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("goal.dial")
        .settling($position, isDragging: isDragging)
    }

    /// The words under the number, without it: "commits a day".
    static func unit(_ goal: Int) -> String {
        String(localized: "goal unit \(goal)", table: "OnboardingGoal",
               comment: "Daily goal step: the words under the large number, which is the goal, as 'commits a day'. The number itself isn't in the text; use it only for the plural.")
    }

    static func words(_ goal: Int) -> String {
        String(localized: "\(goal) commits a day", table: "OnboardingGoal",
               comment: "Daily goal step: the goal in words for VoiceOver, as '5 commits a day'.")
    }

    private var dragging: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if drag?.origin != value.startLocation {
                    let sideways = abs(value.translation.width) >= abs(value.translation.height)
                    drag = (value.startLocation, position, sideways)
                }
                guard let drag, drag.isSideways else { return }
                position = GoalDialMath.position(from: drag.start, movedBy: value.translation.width, scale: scale)
            }
            .onEnded { value in
                defer { drag = nil }
                guard drag?.isSideways == true else { return }
                move(to: GoalDialMath.landing(from: position, velocity: value.velocity.width, scale: scale))
            }
    }

    private func move(to goal: Int) {
        withShippedAnimation(Motion.select) { position = GoalDialMath.clamped(Double(goal)) }
    }
}

/// How hard the goal is: a bar for each level reached, and its name.
private struct LevelLabel: View {
    let level: GoalLevel

    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            HStack(alignment: .bottom, spacing: 2 * unit) {
                ForEach(GoalLevel.allCases, id: \.self) { step in
                    Capsule()
                        .fill(step.rawValue <= level.rawValue ? Color.brandText : Color.surfaceRaised)
                        .frame(width: 4 * unit, height: (6 + 3.4 * CGFloat(step.rawValue)) * unit)
                }
            }
            Text(verbatim: Self.name(level))
                .shippedFont(.rowValue)
                .foregroundStyle(.brandText)
                .contentTransition(.opacity)
        }
        .shippedAnimation(Motion.fade, value: level)
    }

    static func name(_ level: GoalLevel) -> String {
        switch level {
        case .casual:
            return String(localized: "Casual", table: "OnboardingGoal",
                          comment: "Daily goal step: how hard a goal of 1 or 2 commits a day is.")
        case .regular:
            return String(localized: "Regular", table: "OnboardingGoal",
                          comment: "Daily goal step: how hard a goal of 3 or 4 commits a day is.")
        case .serious:
            return String(localized: "Serious", table: "OnboardingGoal",
                          comment: "Daily goal step: how hard a goal of 5 or 6 commits a day is.")
        case .intense:
            return String(localized: "Intense", table: "OnboardingGoal",
                          comment: "Daily goal step: how hard a goal of 7 or more commits a day is.")
        }
    }
}

private extension View {
    /// Moves the dial to a whole goal once a drag ends on none, as one cut
    /// short does: it never lands.
    func settling(_ position: Binding<Double>, isDragging: Bool) -> some View {
        onChange(of: isDragging) { _, isDragging in
            let goal = Double(GoalDialMath.goal(at: position.wrappedValue))
            guard !isDragging, position.wrappedValue != goal else { return }
            withShippedAnimation(Motion.select) { position.wrappedValue = goal }
        }
    }
}

/// The last 28 days as bars, the goal as a line across them that can be
/// dragged too, and how many days would have met it.
private struct GoalHistoryView: View {
    let days: [Int]
    @Binding var position: Double
    let scale: CGFloat

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Where the goal was when the line was picked up, and whether the
    /// finger set off up or down.
    @State private var drag: (origin: CGPoint, start: Double, isUpright: Bool)?
    @GestureState private var isDragging = false

    private static let chartHeight: CGFloat = 116

    private var goal: Int { GoalDialMath.goal(at: position) }

    var body: some View {
        VStack(spacing: Spacing.m) {
            chart
                .accessibilityHidden(true)
            Self.caption(met: GoalStepRules.daysMet(goal: goal, in: days), of: days.count)
                .accessibilityIdentifier("goal.history")
        }
    }

    /// The space the chart and its caption take, drawing nothing.
    static func placeholder(scale: CGFloat) -> some View {
        VStack(spacing: Spacing.m) {
            Color.clear.frame(height: chartHeight * scale)
            caption(met: 0, of: Baseline.length)
        }
        .hidden()
        .accessibilityHidden(true)
    }

    private static func caption(met: Int, of count: Int) -> some View {
        let days = Text("\(met) of the last \(count) days.", tableName: "OnboardingGoal",
                        comment: "Daily goal step: the second line of 'You would have met it on 15 of the last 28 days.', set stronger.")
            .foregroundStyle(.textPrimary)
        return Text("You would have met it on\n\(days)", tableName: "OnboardingGoal",
                    comment: "Daily goal step: how the last days compare with the goal. The placeholder is '15 of the last 28 days.'")
            .shippedFont(.rowValue)
            .foregroundStyle(.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var chart: some View {
        let chart = GoalChartScale(days: days, height: Self.chartHeight * scale)
        return GoalBars(days: days, goal: goal, chart: chart)
        .overlay(alignment: .bottom) {
            GoalLine(isHeld: isDragging)
                .offset(y: -chart.lineHeight(position))
                .padding(.horizontal, -Spacing.s)
        }
        .shippedAnimation(Motion.select, value: goal)
        .contentShape(Rectangle())
        // At accessibility sizes the page scrolls, and a finger here means
        // to scroll it.
        .gesture(raising(chart), including: dynamicTypeSize.isAccessibilitySize ? .none : .all)
        .settling($position, isDragging: isDragging)
    }

    private func raising(_ chart: GoalChartScale) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if drag?.origin != value.startLocation {
                    let upright = abs(value.translation.height) > abs(value.translation.width)
                    drag = (value.startLocation, position, upright)
                }
                guard let drag, drag.isUpright else { return }
                position = chart.position(from: drag.start, raisedBy: -value.translation.height)
            }
            .onEnded { _ in drag = nil }
    }
}

/// A bar a day, orange where the day met the goal. Apart from the line, so
/// it draws again only when the goal changes.
private struct GoalBars: View {
    let days: [Int]
    let goal: Int
    let chart: GoalChartScale

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, commits in
                Capsule()
                    .fill(commits >= goal ? Color.brand : Color.surfaceRaised)
                    .frame(maxWidth: 9)
                    .frame(height: chart.barHeight(commits))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: chart.height, alignment: .bottom)
    }
}

/// The goal's dashed line, with a grip at each end.
private struct GoalLine: View {
    let isHeld: Bool

    var body: some View {
        HStack(spacing: Spacing.xxs) {
            grip
            Dashes()
                .stroke(style: StrokeStyle(lineWidth: isHeld ? 2 : 1.5, lineCap: .round, dash: [2, 4]))
                .frame(height: 0)
            grip
        }
        .foregroundStyle(.textPrimary)
        // Centred on its height above the chart's bottom.
        .frame(height: 0)
    }

    private var grip: some View {
        Capsule().frame(width: 9, height: 3)
    }

    private struct Dashes: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

#if DEBUG
#Preview("Daily goal") {
    OnboardingStepHost(.dailyGoal).onFixture(.notSetUp, inNavigationStack: false)
}
#Preview("Daily goal, no history") {
    OnboardingStepHost(.dailyGoal).environment(\.goalHistory, GoalHistory { nil })
        .onFixture(.notSetUp, inNavigationStack: false)
}
#endif
