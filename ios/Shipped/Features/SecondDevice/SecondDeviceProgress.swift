// SecondDeviceProgress.swift
import Foundation

/// What this device saved of the second-device flow, so opening the app
/// again comes back to the right page. Kept in this device's defaults only.
struct SecondDeviceProgress: Codable, Equatable, Sendable {
    /// Welcome back was answered: from now on the flow opens on finish
    /// setup.
    var welcomed = false
    /// The user chose to start fresh: the flow runs onboarding from the
    /// goal until setup is finished.
    var startedFresh = false
}

/// Where the progress is kept.
struct SecondDeviceProgressStore {
    let defaults: UserDefaults
    static let key = "secondDevice.progress"

    /// The progress saved, or none if nothing is saved or it can't be read.
    func load() -> SecondDeviceProgress {
        guard let data = defaults.data(forKey: Self.key),
              let progress = try? JSONDecoder().decode(SecondDeviceProgress.self, from: data) else {
            return SecondDeviceProgress()
        }
        return progress
    }

    func save(_ progress: SecondDeviceProgress) {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }

    /// The app's own progress.
    static let live = SecondDeviceProgressStore(defaults: .standard)

    #if DEBUG
    /// Progress on fixture data, kept apart from the app's own and cleared
    /// on each launch, as onboarding's is.
    @MainActor static let fixture: SecondDeviceProgressStore = {
        let store = SecondDeviceProgressStore(defaults: UserDefaults(suiteName: "secondDevice.fixture") ?? .standard)
        store.clear()
        return store
    }()
    #endif

    /// The live store, or on fixture data the fixture's.
    @MainActor static func store(for model: AppModel) -> SecondDeviceProgressStore {
        #if DEBUG
        if model.runsOnFixture { return .fixture }
        #endif
        return .live
    }
}

extension OnboardingProgressStore {
    /// The store the onboarding flow uses on `model`'s data, as
    /// `OnboardingFlow` picks it: the app's own, or on fixture data the
    /// fixture's.
    @MainActor static func store(for model: AppModel) -> OnboardingProgressStore {
        #if DEBUG
        if model.runsOnFixture { return .fixture }
        #endif
        return .live
    }
}
