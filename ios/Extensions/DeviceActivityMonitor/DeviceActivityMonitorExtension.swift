// DeviceActivityMonitorExtension.swift
import Foundation
import DeviceActivity
import SharedKit

/// Screen Time wakes this extension when a schedule starts or ends. The
/// day-end schedule starting means the day ended: `LockEnforcer.run` closes
/// it and decides the lock afresh. Any other schedule is the emergency
/// pass's (#101), whose end re-decides the lock. A late or missed callback
/// is corrected at the next entry point.
final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        _ = try? LockEnforcer.run(isDayEnd(activity) ? .dayEnd : .passEnd)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        // The day-end interval ends a minute before the next one starts,
        // which decides then.
        guard !isDayEnd(activity) else { return }
        _ = try? LockEnforcer.run(.passEnd)
    }

    private func isDayEnd(_ activity: DeviceActivityName) -> Bool {
        activity.rawValue == DayEndSchedule.activityName
    }
}
