// StartFresh.swift
import Foundation

/// "Start fresh": a synced marker that hides the history before a day,
/// without deleting it. The days stay in the store and in iCloud, so a later
/// change of mind (the marker set back to `nil`, a newer change) shows them
/// again on every device.
public enum StartFresh {
    /// The marker for starting fresh from `day`, changed at `now`.
    public static func marker(from day: DayKey, at now: Date) -> Stamped<DayKey?> {
        Stamped(day, changedAt: now)
    }

    /// Whether the marker hides `day`.
    public static func hides(_ day: DayKey, markers: SyncedMarkers) -> Bool {
        guard let from = markers.startFresh.value else { return false }
        return day < from
    }

    /// The days the marker leaves showing, in their order.
    public static func visible(_ days: [DayRecord], markers: SyncedMarkers) -> [DayRecord] {
        days.filter { !hides($0.day, markers: markers) }
    }
}
