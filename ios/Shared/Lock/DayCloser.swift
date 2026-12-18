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
    static func readable(_ day: DayKey, _ transaction: StoreTransaction) throws -> DayRecord? {
        do {
            return try transaction.read(.day(day))
        } catch SharedStoreError.newerFormat {
            return nil
        }
    }
}

/// Files recent commits again when the day end or the time zone is not the
/// one the lock last ran with, so each commit counts on the day it now
/// falls in, once (Isaac's ruling on #159).
///
/// The days around now are filed again by the new day end and zone: today
/// and the day before, by both the old and the new ones (two days, or three
/// when the change moves today itself). The closed day the moved boundary
/// touches, the earliest of them, is worked out again by exactly the
/// commits that crossed its end (`DayProgress.movingEnd`), even though it
/// has ended. Days before it stay as they ended. A day that is still open
/// needs nothing more: it counts by the new day end when it closes. A day
/// that closed and is today again (a later day end, or a move west) is
/// opened again, to close by the new day end.
enum DayRefiler {
    /// Files again if the day end or zone moved since the last run, inside
    /// the caller's write, and notes the ones it ran with. The first run on
    /// a device only notes them.
    static func refileIfMoved(_ transaction: StoreTransaction, settings: UserSettings, timeZone: TimeZone,
                              now: Date) throws {
        let current = DayEndSchedule.Registered(dayEnd: settings.dayEnd.value, timeZone: timeZone.identifier)
        let last = try transaction.read(.dayFiling)
        guard last != current else { return }
        var refiled: [DayRecord] = []
        if let last, let lastZone = TimeZone(identifier: last.timeZone) {
            refiled = try refile(transaction, from: (last.dayEnd, lastZone), to: (current.dayEnd, timeZone),
                                 settings: settings, now: now)
        }
        // Noted before the days are written: a closed day is worked out
        // again by the difference, so doing it twice would be wrong, and
        // missing it is not worse than before the change.
        try transaction.write(.dayFiling, current)
        for record in refiled {
            try transaction.write(.day(record.day), record)
        }
    }

    /// The days the move changes, worked out again, not yet written.
    private static func refile(_ transaction: StoreTransaction, from old: (dayEnd: DayEnd, zone: TimeZone),
                               to new: (dayEnd: DayEnd, zone: TimeZone), settings: UserSettings,
                               now: Date) throws -> [DayRecord] {
        let oldToday = try DayBoundary.day(containing: now, dayEnd: old.dayEnd, timeZone: old.zone).day
        let newToday = try DayBoundary.day(containing: now, dayEnd: new.dayEnd, timeZone: new.zone).day
        let first = min(oldToday, newToday).dayNumber - 1
        let days = (first...max(oldToday, newToday).dayNumber).compactMap(DayKey.init(dayNumber:))
        // A day from a newer version of the app is left as it is.
        let stored = try days.compactMap { try DayCloser.readable($0, transaction) }
        let closed = try days.first.map { try DayBoundary.interval(of: $0, dayEnd: old.dayEnd, timeZone: old.zone) }
        let refiled = try DayLedger.refiling(stored, dayEnd: new.dayEnd, timeZone: new.zone).map { record in
            if let closed, record.day == closed.day {
                // The closed day the moved boundary touches.
                let newEnd = try DayBoundary.interval(of: record.day, dayEnd: new.dayEnd, timeZone: new.zone).end
                return DayProgress.movingEnd(of: record, closed: closed, to: newEnd, settings: settings)
            }
            if record.day >= newToday, record.close != nil {
                // Today again, or still to come, after a later day end or a
                // move west: open until it ends by the new day end, and
                // closed then.
                return reopened(record, settings: settings, timeZone: new.zone)
            }
            return record
        }
        return zip(stored, refiled).filter { $0 != $1 }.map(\.1)
    }

    /// `record`, a day that closed and is today or later again, without its
    /// close, with its "met" time by its commits now.
    private static func reopened(_ record: DayRecord, settings: UserSettings, timeZone: TimeZone) -> DayRecord {
        var result = record
        result.close = nil
        result.goalMetAt = try? DayProgress.goalMetAt(result, settings: settings, timeZone: timeZone)
        return result
    }
}
