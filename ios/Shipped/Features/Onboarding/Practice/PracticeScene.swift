// PracticeScene.swift
// Debug builds only: one practice page on its own, on its step's
// background, for the scene launcher, the accessibility audit and
// screenshots. The flow's header isn't drawn; `-scene onboarding` shows
// the steps inside the flow.
#if DEBUG
import SwiftUI

struct PracticeScene: View {
    enum Page: Sendable {
        case locked
        case unlocked
        case dayTwo
        /// Day two once its last commit shipped.
        case streak

        var step: OnboardingStep {
            switch self {
            case .locked: return .practiceLocked
            case .unlocked: return .practiceUnlocked
            case .dayTwo, .streak: return .practiceDayTwo
            }
        }
    }

    let page: Page

    /// A practice of its own, so scenes don't share the app's.
    @State private var practice: PracticeModel
    @State private var surfaces: [OnboardingSurfaceOverride] = []

    init(_ page: Page) {
        self.page = page
        _practice = State(initialValue: PracticeModel(dayTwoShipped: page == .streak))
    }

    var body: some View {
        let surface = surfaces.last(where: { $0.step == page.step })?.surface ?? page.step.surface
        content
            .environment(\.onboardingStep, page.step)
            .environment(\.onboardingSurface, surface)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { surface.background.ignoresSafeArea() }
            .onPreferenceChange(OnboardingSurfaceKey.self) { [surfaces = $surfaces] value in
                surfaces.wrappedValue = value
            }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .locked: PracticeLockedStep(practice: practice)
        case .unlocked: PracticeUnlockedStep(practice: practice)
        case .dayTwo, .streak: PracticeDayTwoStep(practice: practice)
        }
    }
}

#Preview("Step 2") { PracticeScene(.locked) }
#Preview("Step 3") { PracticeScene(.unlocked) }
#Preview("Step 4") { PracticeScene(.dayTwo) }
#Preview("Step 4, streak") { PracticeScene(.streak) }
#endif
