// TodayScreen.swift
import SwiftUI
import SharedKit

/// The Today tab: today's count filling toward the goal with the streak, the
/// goal met, a day off, and once after a missed day, the streak that ended.
/// It reads everything from `AppModel`, so a commit counted while it is on
/// screen shows at once.
struct TodayScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    /// Goes up each time the goal is met while Today is on screen.
    @State private var metMoments = 0
    @State private var isOnScreen = false
    /// The ended streak already shown in this launch, so a store that can't
    /// save "seen" yet doesn't show it again on every return to Today.
    @MainActor private static var shownEnd: DayKey?

    var body: some View {
        let state = TodayState(TodayInput(model: model))
        content(state)
            .background(.canvas)
            .modifier(DebugControlsInset())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { isOnScreen = true }
            .onDisappear { isOnScreen = false }
            .onChange(of: state.isGoalMet) { wasMet, isMet in
                // A goal met while the app was in the background is the
                // recap's to celebrate (#113), not this moment.
                if isOnScreen, scenePhase == .active, !wasMet, isMet { metMoments += 1 }
            }
            .haptic(.goalMet, trigger: metMoments)
            .announces(Self.goalMetWords(state), trigger: metMoments)
            .task(id: state.ended?.lastDay) { showStreakEnded(state.ended) }
            .testMarker("today")
    }

    @ViewBuilder private func content(_ state: TodayState) -> some View {
        switch state.phase {
        case .counting:
            FillStage(state: state, replayRecap: { router.show(.recap) }) {
                TodayHeader(date: TodayDate.weekday(state.day, now: model.now, timeZone: model.timeZone),
                            streak: state.streak, onFill: state.isGoalMet)
            }
        case .dayOff:
            DayOffView(state: state, now: model.now, timeZone: model.timeZone)
        }
    }

    /// The count as VoiceOver reads it (`BigCount`), said when it meets the
    /// goal. A day off shows no count against the goal, so it says nothing.
    static func goalMetWords(_ state: TodayState) -> [String] {
        guard state.phase == .counting else { return [] }
        return [String(localized: "\(state.count) of \(state.goal) commits", table: "DesignSystem",
                       comment: "VoiceOver: today's count against the goal.")]
    }

    /// Opens "Streak ended" once for a streak that ended unseen.
    private func showStreakEnded(_ end: StreakEnd?) {
        guard let end, Self.shownEnd != end.lastDay else { return }
        Self.shownEnd = end.lastDay
        router.show(.streakEnded)
    }
}

/// Debug builds: the fixture controls under Today, in their own strip at
/// the bottom. An overlay would cover the lines under the count, which
/// sit at the bottom on a low fill, a day off or a large text size; the
/// accessibility audit then reads the lines against the buttons and fails
/// their contrast (#209). Release builds get nothing, not even an empty
/// inset.
private struct DebugControlsInset: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG
        content.safeAreaInset(edge: .bottom, spacing: 0) { TodayDebugControls() }
        #else
        content
        #endif
    }
}

#if DEBUG
#Preview("3 of 5") { TodayScreen().onFixture(.threeOfFive) }
#Preview("Goal met") { TodayScreen().onFixture(.goalMet) }
#Preview("7 of 5") { TodayScreen().onFixture(.sevenOfFive) }
#Preview("Day off") { TodayScreen().onFixture(.dayOff) }
#Preview("Streak ended") { TodayScreen().onFixture(.streakEnded) }
#Preview("First day") { TodayScreen().onFixture(.firstDay) }
#endif
