// OnboardingProgress.swift
import Foundation

/// The steps finished on this device, saved after each one, so quitting
/// and opening again returns to the first unfinished step. Kept in this
/// device's defaults only: a second device has its own flow (#106).
struct OnboardingProgress: Codable, Equatable, Sendable {
    var completed: Set<OnboardingStep> = []
}

/// Where the progress is kept.
struct OnboardingProgressStore {
    let defaults: UserDefaults
    static let key = "onboarding.progress"

    /// The progress saved, or none if nothing is saved or it can't be
    /// read: starting over is better than not starting.
    func load() -> OnboardingProgress {
        guard let data = defaults.data(forKey: Self.key),
              let progress = try? JSONDecoder().decode(OnboardingProgress.self, from: data) else {
            return OnboardingProgress()
        }
        return progress
    }

    func save(_ progress: OnboardingProgress) {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }

    /// The app's own progress.
    static let live = OnboardingProgressStore(defaults: .standard)

    #if DEBUG
    /// Progress on fixture data, kept apart from the app's own. Each launch
    /// starts over unless it is given `-keepOnboarding`, so a UI test can
    /// quit and reopen the app to check resuming.
    @MainActor static let fixture: OnboardingProgressStore = {
        let store = OnboardingProgressStore(defaults: UserDefaults(suiteName: "onboarding.fixture") ?? .standard)
        if !ProcessInfo.processInfo.arguments.contains("-keepOnboarding") { store.clear() }
        return store
    }()
    #endif
}
