// DeviceActivityMonitorExtension.swift
import Foundation
import DeviceActivity
import FamilyControls
import SharedKit

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let storage = AppGroupStorage()
    private let shield = ShieldController()

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        let boundary = GitHubClient.mostRecentResetBoundary(
            resetMinutesPastMidnight: storage.resetTimeOfDayMinutes
        )
        var progress = storage.dailyProgress
        progress.reset(at: boundary)
        storage.dailyProgress = progress

        // Let ShieldController decide whether to clear (vacuous goal) or
        // apply the persisted selection — same logic used on reconcile and
        // push-event paths.
        shield.sync(storage: storage)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
    }
}
