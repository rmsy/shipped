// DayCloser.swift
import Foundation

/// Closes the days that ended without a close: yesterday when the day-end
/// callback came late or not at all, and every day in a longer gap (the
/// phone was off, the callbacks didn't fire, the subscription had lapsed),
/// so streaks never judge a past day by today's settings.
///
/// Each day is closed with the kind it had (counting, day off or lapsed)
/// and the goal in effect, from the settings and subscription as best known
/// now. A day already closed is never touched. Only days since this device
/// was first set up are closed: before that, nothing locked here.
enum DayCloser {
    /// The furthest back a gap is closed: a gap longer than this has no
    /// streak to keep.
    static let maxDays = 400
    /// The most days one run closes, oldest first, so a long gap never
    /// costs an extension more memory than its cap allows. The next run
    /// goes on from there.
    static let maxPerRun = 31

    /// The days to close before `today`: from the day after the last closed
    /// day, or from `firstDay` if none was closed, up to yesterday. Never a
    /// day before "start fresh" or more than `maxDays` back, and at most
    /// `maxPerRun` of them.
    static func daysToClose(today: DayKey, lastClosed: DayKey?, firstDay: DayKey?,
                            startFresh: DayKey?) -> [DayKey] {
        guard var day = lastClosed.flatMap({ $0.adding(days: 1) }) ?? firstDay else { return [] }
        if let startFresh, startFresh > day { day = startFresh }
        if let earliest = today.adding(days: -maxDays), earliest > day { day = earliest }
        var days: [DayKey] = []
        while day < today, days.count < maxPerRun {
            days.append(day)
            guard let next = day.adding(days: 1) else { break }
            day = next
        }
        return days
    }

    /// `record` closed at `now`, by the settings, zone and subscription
    /// passed in.
    static func close(_ record: DayRecord, settings: UserSettings, subscription: SubscriptionState?,
                      timeZone: TimeZone, now: Date) throws -> DayRecord {
        let interval = try DayBoundary.interval(of: record.day, dayEnd: settings.dayEnd.value, timeZone: timeZone)
        return try DayProgress.closeDay(record, settings: settings, timeZone: timeZone, closedAt: now,
                                        subscriptionLapsed: SubscriptionLapse.isLapsed(interval,
                                                                                      subscription: subscription,
                                                                                      now: now))
    }

    /// Closes the days before `today` that ended without a close, inside
    /// the caller's write. Notes the first day it ran on this device
    /// (`LockState.setUpSince`), where closing starts. A day from a newer
    /// version of the app is skipped, not closed. Returns the days it
    /// closed.
    @discardableResult
    static func closeEndedDays(_ transaction: StoreTransaction, store: SharedStore, settings: UserSettings,
                               subscription: SubscriptionState?, today: DayKey, timeZone: TimeZone,
                               now: Date) throws -> [DayKey] {
        let since = try transaction.read(.lockState).setUpSince ?? today
        try transaction.update(.lockState) { $0.setUpSince = since }
        // Nearly every run finds yesterday closed: then there is nothing to
        // close, and no need to list the days.
        if let yesterday = today.adding(days: -1), try readable(yesterday, transaction)?.close != nil {
            return []
        }
        var lastClosed: DayKey?
        for day in try store.dayKeys().reversed() where day < today {
            guard day >= since else { break }
            if try readable(day, transaction)?.close != nil {
                lastClosed = day
                break
            }
        }
        var closed: [DayKey] = []
        for day in daysToClose(today: today, lastClosed: lastClosed, firstDay: since,
                               startFresh: try transaction.read(.syncedMarkers).startFresh.value) {
            guard let record = try readable(day, transaction) else { continue }
            try transaction.write(.day(day), try close(record, settings: settings, subscription: subscription,
                                                       timeZone: timeZone, now: now))
            closed.append(day)
        }
        return closed
    }

    /// The day's record, or `nil` for a file from a newer version of the
    /// app, which the store reports.
    private static func readable(_ day: DayKey, _ transaction: StoreTransaction) throws -> DayRecord? {
        do {
            return try transaction.read(.day(day))
        } catch SharedStoreError.newerFormat {
            return nil
        }
    }
}
