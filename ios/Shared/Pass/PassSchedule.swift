// PassSchedule.swift
import Foundation
#if canImport(DeviceActivity)
import DeviceActivity
#endif

/// The one-off Screen Time schedule that wakes the `DeviceActivityMonitor`
/// extension when a pass ends, so it decides the lock again and apps lock.
/// The extension treats every activity but the day end's as a pass ending
/// (`LockEnforcer.Trigger.passEnd`). If the callback is missed, the next
/// entry point locks anyway, because the pass's end time has passed.
public enum PassSchedule {
    /// The activity's name. One at a time: registering replaces it.
    public static let activityName = "shipped.pass"

    /// Registers the schedule for `use`: from its start to its end, rounded
    /// up to the next whole minute, since Screen Time may round to the
    /// minute and a callback a few seconds early would find the pass still
    /// running. Nothing is registered for a pass that has ended by `now`.
    public static func register(_ use: PassUse, now: Date) throws {
        #if canImport(DeviceActivity)
        try register(use, now: now, scheduler: DeviceActivityPassScheduler())
        #endif
    }

    static func register(_ use: PassUse, now: Date, scheduler: PassEndScheduler) throws {
        guard let interval = interval(for: use, now: now) else { return }
        try scheduler.register(start: interval.start, end: interval.end)
    }

    /// What `register` asks Screen Time for, or `nil` once the pass has
    /// ended.
    static func interval(for use: PassUse, now: Date) -> DateInterval? {
        guard use.endsAt > now else { return nil }
        let end = Date(timeIntervalSinceReferenceDate: (use.endsAt.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
        // Screen Time wants at least 15 minutes; the start can be in the
        // past, which starts the interval at once.
        let start = min(use.startedAt, end.addingTimeInterval(-minimumLength))
        return DateInterval(start: start, end: end)
    }

    /// Screen Time's shortest schedule.
    static let minimumLength: TimeInterval = 15 * 60
}

/// Registers the pass's schedule with the system. Tests use a fake.
protocol PassEndScheduler {
    /// Replaces any pass schedule with one from `start` to `end`.
    func register(start: Date, end: Date) throws
}

#if canImport(DeviceActivity)
struct DeviceActivityPassScheduler: PassEndScheduler {
    func register(start: Date, end: Date) throws {
        // Whole dates in UTC, so the schedule doesn't move if the phone's
        // time zone changes while the pass runs.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let fields: Set<Calendar.Component> = [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second]
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(fields, from: start),
            intervalEnd: calendar.dateComponents(fields, from: end),
            repeats: false,
            warningTime: nil
        )
        let name = DeviceActivityName(PassSchedule.activityName)
        let center = DeviceActivityCenter()
        center.stopMonitoring([name])
        try center.startMonitoring(name, during: schedule)
    }
}
#endif
