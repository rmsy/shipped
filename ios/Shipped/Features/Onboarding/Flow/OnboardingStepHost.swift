// OnboardingStepHost.swift
// Debug builds only: one onboarding step on its own, as the flow shows it
// but without the flow's header, for the scene launcher, the accessibility
// audit and screenshots. `-scene onboarding` shows the steps inside the flow.
#if DEBUG
import SwiftUI

/// Hosts a lone step: tells it which step it is, puts it on its surface
/// (the one it sets for itself while it shows, as the flow does) and runs
/// its own Back from VoiceOver's escape gesture. Finishing does nothing.
///
/// A step adds its scene in one registry line:
/// `OnboardingStepHost(.screenTime)`, or with its view given, as the
/// practice's scenes give theirs a practice of their own.
struct OnboardingStepHost<Content: View>: View {
    let step: OnboardingStep
    let content: Content

    @State private var surfaces: [OnboardingSurfaceOverride] = []
    @State private var backs: [OnboardingBackOverride] = []

    init(_ step: OnboardingStep, @ViewBuilder content: () -> Content) {
        self.step = step
        self.content = content()
    }

    var body: some View {
        let surface = surfaces.surface(of: step)
        content
            .environment(\.onboardingStep, step)
            .environment(\.onboardingSurface, surface)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { surface.background.ignoresSafeArea() }
            // Bindings, so the closures stay free of the view's actor.
            .onPreferenceChange(OnboardingSurfaceKey.self) { [surfaces = $surfaces] value in
                surfaces.wrappedValue = value
            }
            .onPreferenceChange(OnboardingBackKey.self) { [backs = $backs] value in
                backs.wrappedValue = value
            }
            .accessibilityAction(.escape) { backs.action(of: step)?() }
    }
}

extension OnboardingStepHost where Content == AnyView {
    /// The step's own view, as the flow shows it.
    init(_ step: OnboardingStep) {
        self.init(step) { AnyView(step.view) }
    }
}
#endif
