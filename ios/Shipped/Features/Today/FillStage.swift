// FillStage.swift
import SwiftUI

/// Today on a counting day: the fill rising behind the count as commits
/// arrive, and covering the screen once the goal is met. The design
/// system's `FillStageLayout` places the fill and the text.
struct FillStage<Header: View>: View {
    /// Nil outside the app's tabs, such as in a test.
    @Environment(Router.self) private var router: Router?
    let state: TodayState
    let header: Header
    /// Called when the met count is tapped.
    let replayRecap: () -> Void

    init(state: TodayState, replayRecap: @escaping () -> Void, @ViewBuilder header: () -> Header) {
        self.state = state
        self.replayRecap = replayRecap
        self.header = header()
    }

    var body: some View {
        let level = state.isGoalMet ? TodayState.metTextLevel : state.fillLevel
        let cover: Double = state.isGoalMet ? 1 : 0
        GeometryReader { proxy in
            let inset = proxy.safeAreaInsets.top
            ScrollView {
                FillStageLayout(
                    level: level,
                    cover: cover,
                    minHeight: proxy.size.height,
                    overscan: proxy.safeAreaInsets
                ) {
                    Rectangle()
                        .fill(.brand)
                        .accessibilityHidden(true)
                    // The text fades under the status bar; the fill doesn't.
                    header
                        .fadesUnderStatusBar(inset: inset)
                    count
                        .padding(.horizontal, Spacing.screen)
                        .padding(.bottom, Spacing.m)
                        .fadesUnderStatusBar(inset: inset)
                    TodayLinesView(count: state.count, goal: state.goal, isGoalMet: state.isGoalMet)
                        .padding(.horizontal, Spacing.screen)
                        .padding(.vertical, Spacing.m)
                        .fadesUnderStatusBar(inset: inset)
                }
                .shippedAnimation(Motion.fill, value: [level, cover])
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
        }
        // The met fill reaches under the status bar; before that it's the
        // canvas's, and the system's again when the day rolls over.
        .statusBar(on: state.isGoalMet && isOnTop ? .light : nil)
    }

    /// Whether Today is the screen showing in the tabs: its tab is picked
    /// and nothing is pushed over it. Its view stays in the window for
    /// about half a second after another tab is picked or a screen slides
    /// in, which would keep its status bar over that screen.
    private var isOnTop: Bool {
        guard let router else { return true }
        return router.tab == .today && router.paths[.today, default: []].isEmpty
    }

    private var count: some View {
        Group {
            let bigCount = BigCount(count: state.count, goal: state.goal, onFill: state.isGoalMet)
                .frame(maxWidth: .infinity, alignment: .leading)
            if state.isGoalMet {
                Button(action: replayRecap) {
                    bigCount.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Plays today's recap.", tableName: "Today",
                                        comment: "VoiceOver hint on Today's count once the goal is met."))
            } else {
                bigCount
            }
        }
        .accessibilityIdentifier("today.count")
    }
}
