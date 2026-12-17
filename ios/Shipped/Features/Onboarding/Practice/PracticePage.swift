// PracticePage.swift
// The layout the four steps share, from the prototype: the headline at the
// top (under "Practice" on steps 2 to 4), the dots in the middle, what the
// step says or asks below them, and its button at the bottom.
import Accessibility
import SwiftUI

struct PracticePage<Footer: View, Action: View>: View {
    /// Steps 2 to 4 are practice, and say so above the headline.
    let isPractice: Bool
    let headline: Text
    let shape: DotShape
    /// The dots' colour; nil draws them in the step's text colour.
    var tint: Color?
    var ripple: DotRipple?
    @ViewBuilder let footer: Footer
    @ViewBuilder let action: Action

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Shortest the field gets, on a short screen or at large text sizes.
    private static var smallestField: CGFloat { 150 }

    var body: some View {
        // At accessibility sizes the button wraps and grows; pinned, it would
        // cover much of the page, so it ends the scrolling content instead.
        let pinned = !typeSize.isAccessibilitySize
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    Spacer(minLength: Spacing.xl)
                    DotField(shape: shape, tint: tint ?? surface.primaryText, ripple: ripple)
                        .frame(maxWidth: .infinity)
                        .frame(height: fieldHeight(in: proxy.size))
                        // The headline and the count say what a silhouette
                        // shows. A number in dots stays readable ("2"), since
                        // the audit reads it as text on screen.
                        .accessibilityHidden(!shape.isNumber)
                    Spacer(minLength: Spacing.xl)
                    footer
                    if !pinned {
                        action.padding(.top, Spacing.xl)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.l)
                .padding(.bottom, pinned ? Spacing.xl : Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinned {
                action
                    .padding(.horizontal, Spacing.screen)
                    .padding(.top, Spacing.s)
                    .padding(.bottom, Spacing.m)
                    // Content scrolling under the button stays hidden behind it.
                    .background(surface.background)
            }
        }
    }

    /// "Practice" and the headline, read by VoiceOver as one heading:
    /// "Practice, Videos are locked."
    private var heading: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if isPractice {
                Text("Practice", tableName: "Practice",
                     comment: "Onboarding steps 2 to 4: the label above the headline, saying nothing here is real.")
                    .shippedFont(.footnote)
                    .foregroundStyle(surface.secondaryText)
            }
            headline
                .shippedFont(.headline)
                .foregroundStyle(surface.primaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("practice.heading")
    }

    /// The prototype's size, smaller when the screen is short or the text
    /// is large, so what is under the dots stays in view.
    private func fieldHeight(in size: CGSize) -> CGFloat {
        let full = CGFloat(shape.referenceHeight)
        let byWidth = full * size.width / CGFloat(DotLayouts.referenceWidth)
        let byHeight = size.height * 0.4
        return max(Self.smallestField, min(full, byWidth, byHeight))
    }
}

/// "2 of 3 commits" and the line under it.
struct PracticeCount: View {
    let commits: Int
    let line: Text

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(Self.count(commits))
                .shippedFont(.title)
                .foregroundStyle(surface.primaryText)
                .contentTransition(.numericText(value: Double(commits)))
                .shippedAnimation(Motion.pop, value: commits)
                .accessibilityIdentifier("practice.count")
            line
                .shippedFont(.lede)
                .foregroundStyle(surface.secondaryText)
                .accessibilityIdentifier("practice.line")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "2 of 3 commits", localized.
    static func count(_ commits: Int) -> String {
        String(localized: "\(commits) of \(PracticeDay.goal) commits", table: "Practice",
               comment: "Practice steps: the pretend count toward the practice goal, as '2 of 3 commits'.")
    }

    /// Says the new count, as the prototype's live count does: VoiceOver
    /// stays on the button that was tapped.
    @MainActor static func announce(_ commits: Int) {
        AccessibilityNotification.Announcement(count(commits)).post()
    }
}

/// A practice step's main button.
struct PracticeButton: View {
    let title: Text
    /// `onboarding.continue` for a button that finishes the step,
    /// `practice.ship` for one that ships a practice commit.
    let identifier: String
    var style: ShippedButtonStyle?
    let action: @MainActor () -> Void

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        Button(action: action) { title }
            .buttonStyle(style ?? surface.buttonStyle)
            .accessibilityIdentifier(identifier)
    }
}

private extension DotShape {
    var isNumber: Bool {
        if case .number = self { return true }
        return false
    }
}
