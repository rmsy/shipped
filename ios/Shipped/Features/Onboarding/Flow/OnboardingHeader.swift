// OnboardingHeader.swift
import SwiftUI

/// The top of every step, as in the prototype: Back on the left, then a
/// dot per step with the current one drawn as a taller bar, and "5 of 13".
struct OnboardingHeader: View {
    let step: OnboardingStep
    let surface: OnboardingSurface
    /// Nil hides Back, as on the first step and Go ship.
    let back: (@MainActor () -> Void)?

    var body: some View {
        HStack(spacing: Spacing.s) {
            backButton
            Spacer(minLength: 0)
            OnboardingProgressView(step: step, surface: surface)
            Spacer(minLength: 0)
            // Balances Back, so the progress sits in the middle.
            spacer
        }
        .padding(.horizontal, Spacing.xs)
        .foregroundStyle(surface.primaryText)
    }

    @ViewBuilder private var backButton: some View {
        if let back {
            Button(action: back) {
                Image(systemName: "chevron.backward")
                    .shippedFont(.emphasis)
                    .frame(width: Size.minimumHitTarget, height: Size.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Back", tableName: "OnboardingFlow",
                                     comment: "Onboarding: the button that goes to the step before."))
            .accessibilityIdentifier("onboarding.back")
        } else {
            spacer
        }
    }

    /// Back's room, empty.
    private var spacer: some View {
        Color.clear.frame(width: Size.minimumHitTarget, height: Size.minimumHitTarget)
            .accessibilityHidden(true)
    }
}

/// The dots and "5 of 13". VoiceOver reads it as one element: "Setup,
/// step 5 of 13". At accessibility text sizes the dots give way to the text.
struct OnboardingProgressView: View {
    let step: OnboardingStep
    let surface: OnboardingSurface

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The prototype's dots: 5 points, 4 apart; the current one 16 tall.
    private static let dot: CGFloat = 5
    private static let gap: CGFloat = 4
    private static let current: CGFloat = 16

    var body: some View {
        HStack(spacing: Spacing.s) {
            if !typeSize.isAccessibilitySize {
                // Drawn beside the element, not in it: the faint dots of the
                // steps to come would otherwise count against the number's
                // contrast in the accessibility audit.
                dots.accessibilityHidden(true)
            }
            number
                // A touch target, all of it hit-testable: the audit asks
                // that of every element, even one that does nothing when
                // tapped.
                .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Setup", tableName: "OnboardingFlow",
                                         comment: "Onboarding: what the progress at the top of each step measures."))
                .accessibilityValue(Text("Step \(step.number) of \(OnboardingStep.count)", tableName: "OnboardingFlow",
                                         comment: "Onboarding: the progress, read by VoiceOver, as 'Step 5 of 13'."))
                .accessibilityIdentifier("onboarding.progress")
        }
    }

    private var dots: some View {
        HStack(spacing: Self.gap) {
            ForEach(OnboardingStep.allCases, id: \.self) { each in
                Capsule()
                    .fill(color(of: each))
                    .frame(width: Self.dot, height: each == step ? Self.current : Self.dot)
            }
        }
        .frame(height: Self.current)
    }

    private var number: some View {
        Text("\(step.number) of \(OnboardingStep.count)", tableName: "OnboardingFlow",
             comment: "Onboarding: the step number beside the progress dots, as '5 of 13'.")
            .shippedFont(.caption)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    /// The current step in the accent, steps done stronger than steps to
    /// come. Increase Contrast strengthens both.
    private func color(of each: OnboardingStep) -> Color {
        if each == step { return surface.accent }
        let high = contrast == .increased
        let done = each.number < step.number
        return surface.primaryText.opacity(done ? (high ? 0.8 : 0.6) : (high ? 0.4 : 0.19))
    }
}
