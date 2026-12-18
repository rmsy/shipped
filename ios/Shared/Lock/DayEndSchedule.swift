// DayEndSchedule.swift
import Foundation
#if canImport(DeviceActivity)
import DeviceActivity
#endif

/// The repeating Screen Time schedule that wakes the `DeviceActivityMonitor`
/// extension at the day end, to close the day and lock. It is registered
/// again only when the day end or the time zone changes, or the system
/// lost it: registering inside the interval may start it at once, so
/// registering on every run could wake the extension in a loop.
public enum DayEndSchedule {
    /// The activity's name. The 0.1 app used the same one, so registering
    /// replaces its schedule.
    public static let activityName = "shipped.dailyReset"

    /// A day end and the zone it is in: the ones the schedule was last
    /// registered for, or the ones days were last filed by.
    struct Registered: Codable, Equatable, Sendable {
        var dayEnd: DayEnd
        /// The zone's identifier.
        var timeZone: String
    }

    /// Registers the schedule for `dayEnd` in `timeZone` unless the store
    /// says it already is (or, with `askSystem`, the system lost it). The
    /// record is saved first, in its own short write, and registering
    /// happens outside the store's lock: a callback the registration starts
    /// then finds the record and doesn't register again. If registering
    /// fails, the record is taken back so the next run tries again.
    static func ensure(dayEnd: DayEnd, timeZone: TimeZone, store: SharedStore, scheduler: DayEndScheduler,
                       askSystem: Bool) throws {
        let wanted = Registered(dayEnd: dayEnd, timeZone: timeZone.identifier)
        let recorded = try store.update(.lockState) { state -> Bool in
            let recorded = state.schedule == wanted
            state.schedule = wanted
            return recorded
        }
        guard !recorded || (askSystem && !scheduler.isRegistered()) else { return }
        do {
            try scheduler.register(dayEnd: dayEnd)
        } catch {
            try? store.update(.lockState) { state in
                if state.schedule == wanted { state.schedule = nil }
            }
            throw error
        }
    }
}

extension StoreKey where Value == DayEndSchedule.Registered? {
    /// The day end and zone the lock last ran with, on this device: when
    /// they differ from now, recent days are filed again (`DayRefiler`).
    /// Saved in the lock's own write, so each change is filed once. `nil`
    /// before the first run.
    static var dayFiling: StoreKey { StoreKey(.device, "day-filing.json") { nil } }
}

/// Registers the day-end schedule with the system. Tests use a fake.
protocol DayEndScheduler {
    func isRegistered() -> Bool
    /// Replaces any schedule with one that starts at `dayEnd` every day.
    func register(dayEnd: DayEnd) throws
}

#if canImport(DeviceActivity)
struct DeviceActivityDayEndScheduler: DayEndScheduler {
    private var name: DeviceActivityName { DeviceActivityName(DayEndSchedule.activityName) }

    func isRegistered() -> Bool {
        DeviceActivityCenter().activities.contains(name)
    }

    func register(dayEnd: DayEnd) throws {
        let start = dayEnd.minutesAfterMidnight
        // Ends a minute before the next start, so it repeats every day; an
        // end before the start is the next day. The schedule is in the
        // phone's time zone.
        let end = (start + 24 * 60 - 1) % (24 * 60)
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: start / 60, minute: start % 60),
            intervalEnd: DateComponents(hour: end / 60, minute: end % 60),
            repeats: true,
            warningTime: nil
        )
        let center = DeviceActivityCenter()
        center.stopMonitoring([name])
        try center.startMonitoring(name, during: schedule)
    }
}
#endif
