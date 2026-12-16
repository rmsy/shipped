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
    /// Goes up each time the goal is met while Today is on screen.
    @State private var metMoments = 0
    @State private var isOnScreen = false
    /// The ended streak "Got it" was tapped for, so it closes even before
    /// the store has saved it.
    @State private var dismissedEnd: DayKey?

    var body: some View {
        let state = TodayState(TodayInput(model: model))
        content(state)
            .background(.canvas)
            .overlay(alignment: .bottom) { debugControls }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { isOnScreen = true }
            .onDisappear { isOnScreen = false }
            .onChange(of: state.isGoalMet) { wasMet, isMet in
                if isOnScreen, !wasMet, isMet { metMoments += 1 }
            }
            .haptic(.goalMet, trigger: metMoments)
            .fullScreenCover(item: endedBinding(state)) { end in
                StreakEndedPage(end: end, day: state.day, now: model.now, timeZone: model.timeZone,
                                todayMet: state.isGoalMet) { markSeen(end) }
            }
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

    /// The streak that ended, until "Got it".
    private func endedBinding(_ state: TodayState) -> Binding<StreakEnd?> {
        Binding(
            get: { state.ended.flatMap { $0.lastDay == dismissedEnd ? nil : $0 } },
            // Only "Got it" closes it, and `markSeen` records that.
            set: { _ in }
        )
    }

    /// Marks the ended streak seen, on every device. If the store can't
    /// save yet it shows again on the next launch, never twice in one.
    private func markSeen(_ end: StreakEnd) {
        dismissedEnd = end.lastDay
        var markers = model.syncedMarkers
        markers.streakEndedSeen = Stamped<DayKey?>(end.lastDay, changedAt: model.source.now)
        try? model.save(.syncedMarkers(markers))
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
