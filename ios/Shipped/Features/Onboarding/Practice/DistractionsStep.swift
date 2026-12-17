// DistractionsStep.swift
import SwiftUI

/// Onboarding step 1: what distracts you. One pick, which the dots take
/// the shape of, then on to the practice lock. The pick only names what
/// the practice locks; the real apps are chosen later, in Screen Time.
struct DistractionsStep: View {
    @Bindable var practice: PracticeModel

    @Environment(\.onboarding) private var onboarding

    init(practice: PracticeModel = .shared) {
        self.practice = practice
    }

    var body: some View {
        PracticePage(
            isPractice: false,
            headline: Text("What’s distracting you?", tableName: "Practice",
                           comment: "Onboarding step 1: the headline over the choices."),
            shape: .symbol(practice.distraction.symbol)
        ) {
            DistractionChoices(selection: $practice.distraction)
        } action: {
            PracticeButton(
                title: Text("Try locking them", tableName: "Practice",
                            comment: "Onboarding step 1: the button that starts the practice lock."),
                identifier: "onboarding.continue"
            ) { onboarding.finish() }
        }
        .haptic(.selection, trigger: practice.distraction)
    }
}

/// The four choices, one picked, as the prototype's radio rows: the name,
/// and a ring that fills with a check when picked.
private struct DistractionChoices: View {
    @Binding var selection: PracticeDistraction

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        VStack(spacing: 0) {
            ForEach(PracticeDistraction.allCases) { choice in
                row(choice, isSelected: choice == selection)
            }
        }
    }

    private func row(_ choice: PracticeDistraction, isSelected: Bool) -> some View {
        Button {
            withShippedAnimation(Motion.select) { selection = choice }
        } label: {
            HStack(spacing: Spacing.m) {
                choice.name
                    .shippedFont(.title3)
                    .foregroundStyle(surface.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                mark(isSelected: isSelected)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: Size.buttonHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("practice.choice.\(choice.rawValue)")
    }

    /// A check in a filled circle when picked, an empty ring when not, so
    /// the pick shows without colour.
    private func mark(isSelected: Bool) -> some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .symbolRenderingMode(.palette)
            .foregroundStyle(
                isSelected ? surface.background : surface.secondaryText,
                isSelected ? surface.primaryText : surface.secondaryText
            )
            .shippedFont(.title3)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Step 1") {
    DistractionsStep(practice: PracticeModel())
        .environment(\.onboardingSurface, .brand)
        .background(OnboardingSurface.brand.background)
}
#endif
