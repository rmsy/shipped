// SecondDeviceFlowModel.swift
import Observation
import SwiftUI
import SharedKit

/// Where the second-device flow is, and moving it: from welcome back to the
/// two steps, back to finish setup, on to the tabs once both are done, or
/// to onboarding when the user starts fresh.
@MainActor
@Observable
final class SecondDeviceFlowModel {
    private(set) var progress: SecondDeviceProgress
    /// The step on screen, if one is; else welcome back or finish setup.
    private(set) var step: SecondDeviceStep?
    /// The user answered the iCloud question this launch.
    private(set) var answeredICloud = false
    /// A save that failed: the page stays, to try again.
    private(set) var saveFailed = false
    /// Counts the failed saves, so each one is announced.
    private(set) var failedSaves = 0

    private let app: AppModel
    private let store: SecondDeviceProgressStore
    private let onboardingStore: OnboardingProgressStore

    init(app: AppModel,
         store: SecondDeviceProgressStore? = nil,
         onboardingStore: OnboardingProgressStore? = nil) {
        self.app = app
        let store = store ?? .store(for: app)
        self.store = store
        self.onboardingStore = onboardingStore ?? .store(for: app)
        progress = store.load()
    }

    var page: SecondDevicePage {
        SecondDevicePage.current(progress: progress, iCloud: app.iCloudStatus,
                                 answeredICloud: answeredICloud, step: step)
    }

    /// The step the main button starts: the first not done on this device.
    var nextStep: SecondDeviceStep? { SecondDeviceStep.next(on: app.device) }

    /// Welcome back or finish setup's button: on to the next step, or,
    /// with both done, to the tabs.
    func goOn() {
        if !progress.welcomed {
            progress.welcomed = true
            store.save(progress)
        }
        if let next = nextStep {
            withShippedAnimation(Motion.rise) { step = next }
        } else {
            finish()
        }
    }

    /// `finished` is done: the next step, or the tabs once there's none.
    /// A late call from a page on its way out does nothing.
    func stepFinished(_ finished: SecondDeviceStep) {
        guard step == finished else { return }
        goOn()
    }

    /// Back from a step: finish setup, showing what is done.
    func back() {
        withShippedAnimation(Motion.rise) { step = nil }
    }

    /// Setup is done on this device: the app shows the tabs, and the lock
    /// can start here.
    private func finish() {
        do {
            try app.finishSetup()
            saveFailed = false
        } catch {
            saveDidFail()
        }
    }

    /// "Start fresh instead", once confirmed: hides the history before
    /// today on every device, keeps linked accounts, and runs onboarding
    /// from the goal. The marker is saved first, so a failed save leaves
    /// the user on welcome back to try again.
    func startFresh() {
        guard let today = app.todayInterval?.day else {
            saveDidFail()
            return
        }
        do {
            try app.save(.syncedMarkers(StartingFresh.markers(app.syncedMarkers, today: today, now: app.now)))
        } catch {
            saveDidFail()
            return
        }
        saveFailed = false
        var onboarding = onboardingStore.load()
        onboarding.completed.formUnion(StartingFresh.skippedSteps)
        onboardingStore.save(onboarding)
        progress.startedFresh = true
        store.save(progress)
    }

    private func saveDidFail() {
        saveFailed = true
        failedSaves += 1
    }

    /// The iCloud question: merge this device's data into the account it
    /// is signed in to now.
    func mergeICloud() async {
        await app.mergeICloudAccounts()
        answeredICloud = true
    }

    /// The iCloud question: not now. This device works alone until the
    /// next launch asks again.
    func keepICloudApart() {
        answeredICloud = true
    }
}
