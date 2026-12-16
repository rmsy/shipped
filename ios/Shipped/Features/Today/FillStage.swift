// FillStage.swift
import SwiftUI

/// Lays out Today on a counting day, from the Today and Today, goal met
/// boards. Its four subviews, in order: the fill, the header, the count and
/// the lines. The count stands on the fill's top edge and the lines hang
/// just under it, inside the fill. The edge rises with `level`, but never so
/// high that the count meets the header, nor so low that the lines leave
/// the bottom, so text is always on the colour it was made for. Once the
/// goal is met the fill grows to cover the whole screen (`cover` 1).
struct FillStageLayout: Layout {
    /// The share of the height under the edge.
    var level: Double
    /// 0 while counting, 1 once the fill covers the screen.
    var cover: Double
    /// The least height to fill: the visible area.
    var minHeight: CGFloat
    /// How far the fill reaches past the top and bottom, into the safe area.
    var overscan: EdgeInsets

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(level, cover) }
        set {
            level = newValue.first
            cover = newValue.second
        }
    }

    /// Where the edge sits, measured down from the top. Pure, for the tests.
    static func edge(level: Double, height: CGFloat, header: CGFloat, count: CGFloat, lines: CGFloat) -> CGFloat {
        let wanted = height * (1 - level)
        let highest = header + count
        let lowest = max(height - lines, highest)
        return min(max(wanted, highest), lowest)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let needed = heights(width: width, subviews).reduce(0, +)
        return CGSize(width: width, height: max(minHeight, needed))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 4 else { return }
        let width = bounds.width
        let measured = heights(width: width, subviews)
        let header = measured[0], count = measured[1], lines = measured[2]
        let edge = bounds.minY + Self.edge(level: level, height: bounds.height, header: header,
                                           count: count, lines: lines)

        subviews[1].place(at: bounds.origin, anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: header))
        subviews[2].place(at: CGPoint(x: bounds.minX, y: edge), anchor: .bottomLeading,
                          proposal: ProposedViewSize(width: width, height: count))
        subviews[3].place(at: CGPoint(x: bounds.minX, y: edge), anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: lines))

        let screenTop = bounds.minY - overscan.top
        let fillTop = edge + (screenTop - edge) * cover
        let fillBottom = bounds.maxY + overscan.bottom
        subviews[0].place(
            at: CGPoint(x: bounds.minX - overscan.leading, y: fillTop),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: width + overscan.leading + overscan.trailing,
                                       height: max(0, fillBottom - fillTop))
        )
    }

    /// The header's, count's and lines' heights at `width`.
    private func heights(width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        subviews.dropFirst().map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }
}

/// Today on a counting day: the fill rising behind the count as commits
/// arrive, and covering the screen once the goal is met.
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

    /// Where the text rests once the goal is met: 40% up, as on the board.
    static let metLevel = 0.4

    var body: some View {
        let level = state.isGoalMet ? Self.metLevel : state.fillLevel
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
                    count
                        .padding(.horizontal, Spacing.screen)
                        .padding(.bottom, Spacing.m)
                    TodayLinesView(count: state.count, goal: state.goal, isGoalMet: state.isGoalMet)
                        .padding(.horizontal, Spacing.screen)
                        .padding(.vertical, Spacing.m)
                }
                .shippedAnimation(Motion.fill, value: [level, cover])
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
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
