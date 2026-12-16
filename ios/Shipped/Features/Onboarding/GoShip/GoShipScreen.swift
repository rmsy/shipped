// GoShipScreen.swift
import FamilyControls
import SwiftUI
import SharedKit

/// Go ship, the last step of onboarding: today at 0 of the goal with the
/// flame unlit, and no buttons. When the first counted commit arrives the
/// flame lights, with a haptic, and the count shows it. The tab bar under
/// it (from the flow) is the way on.
struct GoShipScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboardingSurface) private var surface
    @Environment(\.scenePhase) private var scenePhase
    /// Goes up each time the first commit lands while this is on screen.
    @State private var lightings = 0
    /// How many apps lock, read from the picks when they change.
    @State private var lockedApps: Int?

    /// The flame at the prototype's 276 points of a 390-point phone fills
    /// its 300-point box at most this tall.
    private static let flameHeight: CGFloat = 300
    /// Shortest the flame gets, on a short screen or at large text sizes.
    private static let smallestFlame: CGFloat = 150

    var body: some View {
        let state = GoShipState(count: model.todayCount ?? 0, goal: model.goal,
                                isGoalMet: model.isGoalMet == true, lockedApps: lockedApps)
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    Spacer(minLength: Spacing.xl)
                    flame(lit: state.isLit, height: flameHeight(in: proxy.size))
                    Spacer(minLength: Spacing.xl)
                    count(state)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.l)
                .padding(.bottom, Spacing.xxl)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .modifier(GoShipDebugControls())
        .onChange(of: state.isLit) { wasLit, isLit in
            if !wasLit, isLit, scenePhase == .active { lightings += 1 }
        }
        .onChange(of: state.count, initial: true) { _, count in
            if !model.runsOnFixture { GoShipActivation.live.counted(count) }
        }
        .onChange(of: model.device?.appSelection, initial: true) { _, picks in
            lockedApps = GoShipState.lockedApps(in: picks)
        }
        .haptic(.firstCommit, trigger: lightings)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Go ship.", tableName: "GoShip", comment: "Go ship, the last onboarding step: the headline.")
                .shippedFont(.headline)
                .foregroundStyle(surface.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text("Today", tableName: "GoShip", comment: "Go ship: under the headline, the day it counts.")
                .shippedFont(.lede)
                .foregroundStyle(surface.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func flame(lit: Bool, height: CGFloat) -> some View {
        DotField(
            shape: .flame(lit: lit),
            tint: lit ? nil : surface.secondaryText,
            label: lit
                ? Text("Lit flame", tableName: "GoShip", comment: "Go ship: VoiceOver's name for the flame once a commit counted.")
                : Text("Unlit flame", tableName: "GoShip", comment: "Go ship: VoiceOver's name for the flame before any commit.")
        )
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityIdentifier("goShip.flame")
    }

    private func count(_ state: GoShipState) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text("\(state.count) of \(state.goal) commits", tableName: "GoShip",
                 comment: "Go ship: today's count toward the goal, as '1 of 5 commits'.")
                .shippedFont(.title)
                .foregroundStyle(surface.primaryText)
                .contentTransition(.numericText(value: Double(state.count)))
                .shippedAnimation(Motion.pop, value: state.count)
                .accessibilityIdentifier("goShip.count")
            state.line
                .shippedFont(.lede)
                .foregroundStyle(surface.secondaryText)
                .accessibilityIdentifier("goShip.line")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The prototype's height, smaller when the screen is short or the text
    /// is large, so the count stays in view.
    private func flameHeight(in size: CGSize) -> CGFloat {
        let byWidth = Self.flameHeight * size.width / 390
        let byHeight = size.height * 0.4
        return max(Self.smallestFlame, min(Self.flameHeight, byWidth, byHeight))
    }
}

/// Debug builds: Today's fixture controls (the prototype's "land a
/// commit"), in their own strip at the bottom. An overlay would cover the
/// count at large text sizes, and the accessibility audit then fails its
/// contrast, as it did on Today (#209). Release builds get nothing.
private struct GoShipDebugControls: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG
        content.safeAreaInset(edge: .bottom, spacing: 0) { TodayDebugControls() }
        #else
        content
        #endif
    }
}

/// What Go ship says, worked out from today's numbers.
struct GoShipState: Equatable {
    let count: Int
    let goal: Int
    let isGoalMet: Bool
    /// How many apps lock; nil when the picks aren't apps alone.
    let lockedApps: Int?

    /// The flame lights with the first counted commit.
    var isLit: Bool { count > 0 }

    /// Under the count: the apps locked, then how many commits are left,
    /// then the apps unlocked.
    var line: Text {
        if isGoalMet {
            if let apps = lockedApps {
                return Text("\(apps) apps unlocked", tableName: "GoShip",
                            comment: "Go ship, once the goal is met: how many apps opened, as '3 apps unlocked'.")
            }
            return Text("Apps unlocked", tableName: "GoShip",
                        comment: "Go ship, once the goal is met, when what was picked isn't only apps.")
        }
        if count == 0 {
            if let apps = lockedApps {
                return Text("\(apps) apps locked", tableName: "GoShip",
                            comment: "Go ship, before any commit: how many apps are locked, as '3 apps locked'.")
            }
            return Text("Apps locked", tableName: "GoShip",
                        comment: "Go ship, before any commit, when what was picked isn't only apps.")
        }
        return Text("\(max(0, goal - count)) more to unlock", tableName: "GoShip",
                    comment: "Go ship, after a commit: how many more commits open the apps, as '4 more to unlock'.")
    }
}

extension GoShipState {
    /// How many apps were picked to lock, when the picks are apps alone.
    /// Categories and websites can't be counted as apps, so then it is nil
    /// and Go ship doesn't give a number.
    static func lockedApps(in selection: Data?) -> Int? {
        guard let selection,
              let picked = try? JSONDecoder().decode(FamilyActivitySelection.self, from: selection),
              picked.categoryTokens.isEmpty, picked.webDomainTokens.isEmpty,
              !picked.applicationTokens.isEmpty else { return nil }
        return picked.applicationTokens.count
    }
}

#if DEBUG
#Preview("First day") { GoShipScreen().onFixture(.firstDay) }
#Preview("3 of 5") { GoShipScreen().onFixture(.threeOfFive) }
#Preview("Goal met") { GoShipScreen().onFixture(.goalMet) }
#endif
