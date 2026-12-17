// OnboardingFlow.swift
import SwiftUI
import SharedKit
import UIKit

/// The onboarding flow: its 13 steps in order, Back, the progress, and Go
/// ship. The app shows it until setup is finished. It resumes at the
/// first unfinished step and skips steps whose result is already there.
///
/// From Go ship the tab bar shows, and picking a tab ends the flow
/// (`AppModel.finishSetup()`); setup itself was finished with the paywall,
/// so the next open goes straight to Today.
struct OnboardingFlow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        OnboardingFlowContent(app: model, store: Self.progressStore(for: model))
    }

    /// Fixture data keeps its progress apart from the app's own.
    @MainActor private static func progressStore(for model: AppModel) -> OnboardingProgressStore {
        #if DEBUG
        if model.runsOnFixture { return .fixture }
        #endif
        return .live
    }
}

private struct OnboardingFlowContent: View {
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flow: OnboardingFlowModel
    @State private var backOverrides: [OnboardingBackOverride] = []
    @State private var surfaceOverrides: [OnboardingSurfaceOverride] = []

    init(app: AppModel, store: OnboardingProgressStore) {
        _flow = State(initialValue: OnboardingFlowModel(app: app, store: store))
    }

    var body: some View {
        TabView(selection: tab) {
            page
                .toolbar(flow.step == .goShip ? .visible : .hidden, for: .tabBar)
                .tabItem { label(of: .today) }
                .tag(AppTab.today)
            // Never seen: picking one of these ends the flow, and the app's
            // own tabs take over on that tab.
            ForEach(AppTab.allCases.filter { $0 != .today }, id: \.self) { other in
                surface.background
                    .ignoresSafeArea()
                    .tabItem { label(of: other) }
                    .tag(other)
            }
        }
        .tint(ShippedColor.brandText.color)
        // Dark type on the orange, in dark mode too.
        .onboardingStatusBar(for: surface)
    }

    private var page: some View {
        steps
            .safeAreaInset(edge: .top, spacing: 0) {
                OnboardingHeader(step: flow.step, surface: surface, back: backAction)
            }
            .background { background }
            // Bindings, so the closures stay free of the view's actor.
            .onPreferenceChange(OnboardingBackKey.self) { [overrides = $backOverrides] value in
                overrides.wrappedValue = value
            }
            .onPreferenceChange(OnboardingSurfaceKey.self) { [overrides = $surfaceOverrides] value in
                overrides.wrappedValue = value
            }
            .accessibilityAction(.escape) { escape() }
            .onChange(of: flow.step, initial: true) { stepShown() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { flow.left() }
            }
    }

    /// The step on screen, and the one on its way out while they swap.
    private var steps: some View {
        ZStack {
            ForEach([flow.step], id: \.self) { step in
                step.view
                    .environment(\.onboardingStep, step)
                    .environment(\.onboarding, flow.actions(for: step))
                    .environment(\.onboardingSurface, surface(of: step))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .testMarker("onboarding.step.\(step.rawValue)")
                    .transition(transition)
            }
        }
    }

    private var background: some View {
        surface.background
            .ignoresSafeArea()
            .shippedAnimation(Motion.colorChange, value: surface)
    }

    /// Back, when the step on screen has one.
    private var backAction: (@MainActor () -> Void)? {
        guard flow.canGoBack else { return nil }
        return { back() }
    }

    /// VoiceOver's escape gesture goes back.
    private func escape() {
        if flow.canGoBack { back() }
    }

    private func stepShown() {
        flow.shown()
        // VoiceOver starts again at the top of the new step.
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    /// The step's own Back if it set one, else the step before.
    private func back() {
        if let override = backOverrides.last(where: { $0.step == flow.step }) {
            override.action()
        } else {
            flow.back()
        }
    }

    private var surface: OnboardingSurface { surface(of: flow.step) }

    private func surface(of step: OnboardingStep) -> OnboardingSurface {
        surfaceOverrides.last(where: { $0.step == step })?.surface ?? step.surface
    }

    /// As in the prototype: the old page leaves the way the flow moves and
    /// the new one rises in after it; going back, both run the other way.
    /// Under Reduce Motion, a cross-fade.
    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let sign: CGFloat = flow.direction == .forward ? 1 : -1
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: sign * Spacing.xl)),
            removal: .opacity
                .combined(with: .offset(y: -sign * Spacing.card))
                .combined(with: .scale(scale: 0.98))
                .animation(Motion.fade.animation)
        )
    }

    /// Today shows Go ship; picking another tab leaves the flow for it.
    private var tab: Binding<AppTab> {
        Binding(
            get: { .today },
            set: { picked in
                guard picked != .today else { return }
                router.tab = picked
                flow.leave()
            }
        )
    }

    private func label(of tab: AppTab) -> some View {
        Label { tab.title } icon: { Image(systemName: tab.systemImage) }
    }
}

#if DEBUG
#Preview("Onboarding") { OnboardingFlow().onFixture(.notSetUp, inNavigationStack: false) }
#endif
