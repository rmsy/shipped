// SettingsGoalPage.swift
import SwiftUI
import SharedKit

/// The daily goal. Not drawn on the boards, so built like Days and Day
/// ends: the number large, with a button either side to change it.
struct SettingsGoalPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// The goal being edited; `nil` until the page first appears.
    /// Whether the last Done failed to save.
    @State private var saveFailed = false
    @State private var draft: Int?

    var body: some View {
        let goal = draft ?? model.goal
        SettingsPageLayout(
            headline: Text("How many commits a day?", tableName: "Settings",
                           comment: "Daily goal page: the headline."),
            lede: Text("Your apps open once you ship this many.", tableName: "Settings",
                       comment: "Daily goal page: the line under the headline."),
            locksAgain: locksAgain(goal),
            saveFailed: saveFailed,
            marker: "settings.page.goal",
            done: { save(goal) }
        ) {
            GoalStepper(goal: Binding(get: { goal }, set: { draft = $0 }))
        }
        .onAppear { draft = draft ?? model.goal }
    }

    private func locksAgain(_ goal: Int) -> Bool {
        guard goal != model.goal else { return false }
        var changed = model.settings
        changed.goal.value = goal
        return SettingsLockCheck.locksAgain(from: model.settings, to: changed, snapshot: model.snapshot,
                                            now: model.now, timeZone: model.timeZone)
    }

    private func save(_ goal: Int) {
        do {
            if goal != model.goal {
                try model.changeSettings { settings, now in
                    settings.goal = Stamped(goal, changedAt: now)
                }
            }
            router.dismiss()
        } catch {
            saveFailed = true
        }
    }
}

/// The goal, large, between a minus and a plus. VoiceOver reads the number
/// as one adjustable element: swipe up or down to change it.
private struct GoalStepper: View {
    @Binding var goal: Int

    @ScaledMetric(relativeTo: .title) private var buttonSize: CGFloat = Size.buttonHeight

    var body: some View {
        HStack(spacing: Spacing.m) {
            step(by: -1, systemImage: "minus", identifier: "settings.goal.fewer")
            VStack(spacing: Spacing.xxs) {
                Text(goal, format: .number)
                    .shippedFont(.numeral)
                    .foregroundStyle(.brandText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: Double(goal)))
                words
                    .shippedFont(.rowValue)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Daily goal", tableName: "Settings", comment: "Title of the daily goal page in Settings."))
            .accessibilityValue(words)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: change(by: 1)
                case .decrement: change(by: -1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("settings.goal.value")
            step(by: 1, systemImage: "plus", identifier: "settings.goal.more")
        }
        .shippedAnimation(Motion.select, value: goal)
    }

    private var words: Text {
        Text("\(goal) commits a day", tableName: "Settings",
             comment: "Daily goal page: under the number, the goal in words, as '5 commits a day'.")
    }

    private func change(by delta: Int) {
        let next = goal + delta
        if CommitGoal.range.contains(next) { goal = next }
    }

    private func step(by delta: Int, systemImage: String, identifier: String) -> some View {
        let next = goal + delta
        return Button {
            change(by: delta)
        } label: {
            Image(systemName: systemImage)
                .shippedFont(.title3)
                .foregroundStyle(.textPrimary)
                .frame(width: buttonSize, height: buttonSize)
                .background(.surfaceRaised, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!CommitGoal.range.contains(next))
        .opacity(CommitGoal.range.contains(next) ? 1 : 0.4)
        .accessibilityLabel(delta < 0
            ? Text("Fewer commits", tableName: "Settings", comment: "Daily goal page: the minus button.")
            : Text("More commits", tableName: "Settings", comment: "Daily goal page: the plus button."))
        .accessibilityIdentifier(identifier)
    }
}

#if DEBUG
#Preview("Goal met") { SettingsGoalPage().onFixture(.goalMet) }
#endif
