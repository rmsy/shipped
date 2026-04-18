// DeviceActivityScheduler.swift
import Foundation
#if canImport(DeviceActivity)
import DeviceActivity
#endif

/// Configures the single daily DeviceActivity schedule used to trigger the
/// monitor extension at the user's reset time.
public enum DeviceActivityScheduler {
    public static let activityName = "shipped.dailyReset"

    public static func rescheduleDailyInterval(minutesAfterLocalMidnight: Int) {
        #if canImport(DeviceActivity)
        let hour = minutesAfterLocalMidnight / 60
        let minute = minutesAfterLocalMidnight % 60
        // End one minute before the next start so the schedule repeats cleanly
        // every 24 hours. DeviceActivity interprets end < start as "next day".
        let endMinute = (minute + 59) % 60
        let endHour = minute + 59 >= 60 ? hour : (hour + 23) % 24

        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: hour, minute: minute),
            intervalEnd: DateComponents(hour: endHour, minute: endMinute),
            repeats: true,
            warningTime: nil
        )

        let center = DeviceActivityCenter()
        center.stopMonitoring([.init(activityName)])
        do {
            try center.startMonitoring(.init(activityName), during: schedule)
        } catch {
            #if DEBUG
            print("DeviceActivity startMonitoring failed: \(error)")
            #endif
        }
        #endif
    }
}
