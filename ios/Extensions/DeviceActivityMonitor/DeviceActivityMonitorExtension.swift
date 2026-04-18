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
        var progress = storage.dailyProgress
        progress.reset(to: Date())
        storage.dailyProgress = progress

        // Re-apply the shield from the persisted selection.
        if let data = storage.shieldedAppsSelection,
           let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            shield.apply(selection: selection)
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
    }
}
