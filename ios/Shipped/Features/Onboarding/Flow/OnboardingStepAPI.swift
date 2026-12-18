// OnboardingStepAPI.swift
// What a step's view uses from the flow: finishing, and changing Back or
// its background while it shows. Outside the flow (a step reused by #106)
// each of these does nothing.
import SwiftUI

/// What a step calls to move the flow on.
struct OnboardingActions {
    /// The step is done: save that, and go to the next one.
    var finish: @MainActor () -> Void = {}
}

extension EnvironmentValues {
    /// `@Environment(\.onboarding) private var onboarding`, then
    /// `onboarding.finish()` when the step is done.
    @Entry var onboarding = OnboardingActions()

    /// The surface the step sits on, for its text and buttons.
    @Entry var onboardingSurface: OnboardingSurface = .canvas

    /// The step this view belongs to, set by the flow on each step's page.
    @Entry var onboardingStep: OnboardingStep? = nil
}

extension View {
    /// While `isActive`, Back runs `action` instead of going to the step
    /// before, as Back from the practice's day two returns to its first
    /// page, and Back from the trial reminder to the paywall.
    func onboardingBack(isActive: Bool = true, perform action: @escaping @MainActor () -> Void) -> some View {
        modifier(OnboardingBackModifier(isActive: isActive, action: action))
    }

    /// Changes the step's background while it shows, as the practice's day
    /// two turns from orange to the screen's own background.
    func onboardingSurface(_ surface: OnboardingSurface) -> some View {
        modifier(OnboardingSurfaceModifier(surface: surface))
    }
}

/// A step's own Back, tagged with its step so a page on its way out
/// can't keep it.
struct OnboardingBackOverride: Equatable {
    let step: OnboardingStep
    let id: UUID
    let action: @MainActor () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.step == rhs.step && lhs.id == rhs.id }
}

extension [OnboardingBackOverride] {
    /// The Back `step` set for itself, if it set one.
    func action(of step: OnboardingStep) -> (@MainActor () -> Void)? {
        last(where: { $0.step == step })?.action
    }
}

struct OnboardingBackKey: PreferenceKey {
    static let defaultValue: [OnboardingBackOverride] = []
    static func reduce(value: inout [OnboardingBackOverride], nextValue: () -> [OnboardingBackOverride]) {
        value += nextValue()
    }
}

/// A step's own surface, tagged with its step.
struct OnboardingSurfaceOverride: Equatable {
    let step: OnboardingStep
    let surface: OnboardingSurface
}

extension [OnboardingSurfaceOverride] {
    /// The surface `step` set for itself, else its own from the prototype.
    func surface(of step: OnboardingStep) -> OnboardingSurface {
        last(where: { $0.step == step })?.surface ?? step.surface
    }
}

struct OnboardingSurfaceKey: PreferenceKey {
    static let defaultValue: [OnboardingSurfaceOverride] = []
    static func reduce(value: inout [OnboardingSurfaceOverride], nextValue: () -> [OnboardingSurfaceOverride]) {
        value += nextValue()
    }
}

private struct OnboardingBackModifier: ViewModifier {
    let isActive: Bool
    let action: @MainActor () -> Void
    @Environment(\.onboardingStep) private var step
    /// New each time it becomes active, so the flow sees the change.
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .preference(key: OnboardingBackKey.self, value: override)
            .onChange(of: isActive) { id = UUID() }
    }

    private var override: [OnboardingBackOverride] {
        guard isActive, let step else { return [] }
        return [OnboardingBackOverride(step: step, id: id, action: action)]
    }
}

private struct OnboardingSurfaceModifier: ViewModifier {
    let surface: OnboardingSurface
    @Environment(\.onboardingStep) private var step

    func body(content: Content) -> some View {
        content.preference(key: OnboardingSurfaceKey.self,
                           value: step.map { [OnboardingSurfaceOverride(step: $0, surface: surface)] } ?? [])
    }
}
