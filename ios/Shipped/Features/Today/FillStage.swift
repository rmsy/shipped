// FillStage.swift
import SwiftUI

/// Today on a counting day: the fill rising behind the count as commits
/// arrive, and covering the screen once the goal is met. The design
/// system's `FillStageLayout` places the fill and the text.
struct FillStage<Header: View>: View {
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
                    header
                        .edgeDemoFade(under: proxy.safeAreaInsets.top)
                    count
                        .padding(.horizontal, Spacing.screen)
                        .padding(.bottom, Spacing.m)
                        .edgeDemoFade(under: proxy.safeAreaInsets.top)
                    TodayLinesView(count: state.count, goal: state.goal, isGoalMet: state.isGoalMet)
                        .padding(.horizontal, Spacing.screen)
                        .padding(.vertical, Spacing.m)
                        .edgeDemoFade(under: proxy.safeAreaInsets.top)
                }
                .shippedAnimation(Motion.fill, value: [level, cover])
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
            .edgeDemo()
        }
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
