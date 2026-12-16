// OnboardingFlowModel.swift
import Observation
import SwiftUI

/// Where the flow is, and moving it: forward when a step finishes, back
/// from the header, saving progress after each step and logging the
/// funnel.
@MainActor
@Observable
final class OnboardingFlowModel {
    enum Direction: Sendable {
        case forward, back
    }

    /// The step on screen.
    private(set) var step: OnboardingStep
    /// Which way the last move went, so the pages slide that way.
    private(set) var direction: Direction = .forward

    private let app: AppModel
    private let store: OnboardingProgressStore
    /// Off on fixture data, as in previews and tests.
    private let logsEvents: Bool
    @ObservationIgnored private var progress: OnboardingProgress
    /// A move waiting for the page on its way out to take the new
    /// direction; further taps until it lands are ignored.
    @ObservationIgnored private var pending: OnboardingStep?

    init(app: AppModel, store: OnboardingProgressStore) {
        self.app = app
        self.store = store
        logsEvents = !app.runsOnFixture
        let progress = store.load()
        self.progress = progress
        step = OnboardingNavigation.resume(completed: progress.completed, snapshot: app.snapshot)
    }

    /// Back is shown on every step but the first, as in the prototype.
    var canGoBack: Bool {
        OnboardingNavigation.previous(before: step, snapshot: app.snapshot) != nil
    }

    /// What `step`'s page calls. Bound to that step, so a late tap on a
    /// page on its way out can't finish the step after it.
    func actions(for step: OnboardingStep) -> OnboardingActions {
        OnboardingActions { [weak self] in self?.finish(step) }
    }

    /// `caller` finished: save it and go on. Finishing the
    /// paywall finishes setup, so from Go ship on the app opens on Today
    /// (and the lock can start); the flow stays on screen until the user
    /// leaves it.
    func finish(_ caller: OnboardingStep) {
        guard pending == nil, caller == step else { return }
        let finished = step
        progress.completed.insert(finished)
        store.save(progress)
        log(.onboardingStepCompleted(finished))
        guard let next = OnboardingNavigation.next(after: finished, snapshot: app.snapshot) else { return }
        if next == .goShip {
            // Saving it doesn't leave the flow: the root stays on a flow
            // until it calls `finishSetup()`.
            try? app.save(.setupFinished)
        }
        move(to: next, .forward)
    }

    /// Goes to the step before, skipping steps already satisfied.
    func back() {
        guard pending == nil,
              let previous = OnboardingNavigation.previous(before: step, snapshot: app.snapshot) else { return }
        move(to: previous, .back)
    }

    /// The step came on screen.
    func shown() {
        log(.onboardingStepShown(step))
    }

    /// The app went to the background with the flow on screen.
    func left() {
        log(.onboardingLeft(step))
    }

    /// The user picked a tab from Go ship: the flow is over.
    func leave() {
        log(.onboardingStepCompleted(.goShip))
        try? app.finishSetup()
    }

    private func log(_ event: AnalyticsEvent) {
        if logsEvents { Analytics.log(event) }
    }

    private func move(to next: OnboardingStep, _ direction: Direction) {
        pending = next
        self.direction = direction
        // The page on its way out takes its transition from the render
        // before it is removed, so the direction lands first.
        Task { @MainActor in
            withShippedAnimation(Motion.rise) { self.step = next }
            self.pending = nil
        }
    }
}

extension AppModel {
    /// Whether the data is a fixture's, as in previews, tests and the scene
    /// launcher: the flow then logs nothing and keeps its progress apart.
    var runsOnFixture: Bool {
        #if DEBUG
        return source is FakeStore
        #else
        return false
        #endif
    }
}
