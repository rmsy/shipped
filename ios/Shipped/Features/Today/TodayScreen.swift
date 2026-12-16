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
            .overlay(alignment: .bottom) { debugControls }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { isOnScreen = true }
            .onDisappear { isOnScreen = false }
            .onChange(of: state.isGoalMet) { wasMet, isMet in
                // A goal met while the app was in the background is the
                // recap's to celebrate (#113), not this moment.
                if isOnScreen, scenePhase == .active, !wasMet, isMet { metMoments += 1 }
            }
            .haptic(.goalMet, trigger: metMoments)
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

    @ViewBuilder private var debugControls: some View {
        #if DEBUG
        TodayDebugControls()
        #endif
    }

    /// Opens "Streak ended" once for a streak that ended unseen.
    private func showStreakEnded(_ end: StreakEnd?) {
        guard let end, Self.shownEnd != end.lastDay else { return }
        Self.shownEnd = end.lastDay
        router.show(.streakEnded)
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
