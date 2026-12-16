// DeviceActivityMonitorExtension.swift
import Foundation
import DeviceActivity
import SharedKit

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    /// The day-end schedule fired: close yesterday and decide the lock
    /// afresh. A missed callback is corrected at the next entry point.
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        _ = try? LockEnforcer.run(.dayEnd)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
    }
}
