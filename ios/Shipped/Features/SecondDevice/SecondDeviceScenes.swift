// SecondDeviceScenes.swift
// Debug builds only: the second-device flow's scenes that need more than a
// fixture, for the scene launcher, the UI tests and the audit. Debug only,
// so its words aren't localised.
#if DEBUG
import SwiftUI
import SharedKit

extension SecondDeviceFlow {
    /// The flow as it opens after welcome back was answered: on finish
    /// setup. Its progress is kept apart from the app's and the plain
    /// scene's, so neither changes the other.
    static func afterWelcome() -> SecondDeviceFlow {
        SecondDeviceFlow(store: welcomedStore)
    }

    @MainActor private static let welcomedStore: SecondDeviceProgressStore = {
        let store = SecondDeviceProgressStore(defaults: UserDefaults(suiteName: "secondDevice.fixture.welcomed") ?? .standard)
        store.save(SecondDeviceProgress(welcomed: true))
        return store
    }()
}

/// A new device's first launch, as the app's root shows it, with iCloud
/// answering late: after `delay` with the second device's data, or never.
/// The wait shows, then welcome back; or, when nothing comes, onboarding
/// once the wait is over.
struct ICloudWaitScene: View {
    enum Answer {
        case dataAfter(Duration)
        case never
    }

    let answer: Answer

    @Environment(AppModel.self) private var model
    @State private var installed = false

    var body: some View {
        if installed {
            root
        } else {
            Color.brand.ignoresSafeArea().onAppear { install() }
        }
    }

    /// What `RootView` shows for the first two screens.
    @ViewBuilder private var root: some View {
        switch model.screen {
        case .onboarding:
            ICloudWait { OnboardingFlow().testMarker("root.onboarding") }
        case .secondDevice:
            SecondDeviceFlow().testMarker("root.secondDevice")
        case .tabs:
            Text(verbatim: "Tabs").accessibilityIdentifier("root.tabs")
        }
    }

    /// iCloud that hasn't answered yet, and, if it will, its answer.
    private func install() {
        let iCloud = LateICloud()
        model.iCloud = AppModel.ICloudSync(
            status: { iCloud.status },
            hasAnswered: { iCloud.hasAnswered },
            resumeAfterDeletion: {},
            mergeIntoCurrentAccount: {}
        )
        installed = true
        guard case .dataAfter(let delay) = answer, let store = model.source as? FakeStore else { return }
        Task {
            try? await Task.sleep(for: delay)
            // As sync does: the data is in the store before iCloud answers.
            store.replace(Fixture.secondDevice.snapshot(now: store.now, timeZone: store.timeZone))
            iCloud.status = .on
            iCloud.hasAnswered = true
        }
    }
}

@MainActor
@Observable
private final class LateICloud {
    var status: CloudSyncStatus = .starting
    var hasAnswered = false
}
#endif
