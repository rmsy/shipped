// PracticePage.swift
// The layout the four steps share, from the prototype: the headline at the
// top (under "Practice" on steps 2 to 4), the dots in the middle, what the
// step says or asks below them, and its button at the bottom. It is the
// onboarding's dot page (`OnboardingDotPage`) with the practice's heading.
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
    /// What the dots say to VoiceOver, for a number: "2-day streak" rather
    /// than "2".
    var dotsLabel: Text?
    var dotsIdentifier: String?
    @ViewBuilder let footer: Footer
    @ViewBuilder let action: Action

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        // Unlabelled, the field is hidden from VoiceOver (`DotField`): the
        // headline and the count say what a silhouette shows. A number in
        // dots can't be hidden, since the audit reads it as text, so it
        // takes a label that says what it counts.
        OnboardingDotPage(
            field: DotField(shape: shape, tint: tint ?? surface.primaryText,
                            label: dotsLabel, ripple: ripple),
            fieldIdentifier: dotsIdentifier
        ) {
            heading
        } footer: {
            footer
        } action: {
            action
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
}

/// "2 of 3 commits" and the line under it.
struct PracticeCount: View {
    let commits: Int
    let line: Text

    var body: some View {
        OnboardingCount(value: commits, count: Text(Self.count(commits)), line: line, identifier: "practice")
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
