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
/// commits that crossed its end (`DayProgress.movingBounds`), even though it
/// has ended, and its close then says it is counted by the new day end
/// (`DayClose.countedBy`). Days before it stay as they ended. A day that is
/// still open needs nothing more: it counts by the new day end when it
/// closes. A day that closed and is today again (a later day end, or a move
/// west) is opened again, to close by the new day end.
///
/// The same happens when today's or yesterday's close came from another
/// device that counted it by an older day-end setting: it is worked out from
/// the day end that close names, so whichever order iCloud brings the
/// setting and the day in, each close is worked out once.
enum DayRefiler {
    /// Files again if the day end or zone moved since the last run, or a
    /// close counted by an older day-end setting synced in, inside the
    /// caller's write, and notes the day end and zone it ran with. The first
    /// run on a device only notes them.
    static func refileIfMoved(_ transaction: StoreTransaction, settings: UserSettings, timeZone: TimeZone,
                              now: Date) throws {
        let current = DayEndSchedule.Registered(dayEnd: settings.dayEnd.value, timeZone: timeZone.identifier)
        let last = try transaction.read(.dayFiling)
        let refiled = try refiled(since: last, settings: settings, timeZone: timeZone, now: now) {
            try DayCloser.readable($0, transaction)
        }
        // Noted before the days are written: a close without `countedBy` is
        // worked out again by the difference, so doing it twice would be
        // wrong, and missing it is not worse than before the change.
        if last != current { try transaction.write(.dayFiling, current) }
        for record in refiled {
            try transaction.write(.day(record.day), record)
        }
    }

    /// Reads a day's record: empty for a day nothing was filed in, `nil`
    /// for one from a newer version of the app.
    typealias ReadDay = (DayKey) throws -> DayRecord?

    /// The days a run would file again, worked out again and not written:
    /// empty when nothing moved. `last` is the day end and zone the days
    /// were last filed by. Pure, so a settings change can be tried out
    /// before it is saved (`LockFacts`).
    static func refiled(since last: DayEndSchedule.Registered?, settings: UserSettings, timeZone: TimeZone,
                        now: Date, day: ReadDay) throws -> [DayRecord] {
        let current = DayEndSchedule.Registered(dayEnd: settings.dayEnd.value, timeZone: timeZone.identifier)
        let new = Basis(dayEnd: settings.dayEnd.value, zone: timeZone, stamp: DayEndBasis(settings, timeZone: timeZone))
        var old: (dayEnd: DayEnd, zone: TimeZone)?
        if last != current, let last, let zone = TimeZone(identifier: last.timeZone) {
            old = (last.dayEnd, zone)
        } else if last == current {
            old = try staleSyncedClose(new: new, now: now, day: day)
        }
        return try old.map { try refile(from: $0, to: new, settings: settings, now: now, day: day) } ?? []
    }

    /// The day end a run files by, and the close stamp that goes with it.
    private struct Basis {
        var dayEnd: DayEnd
        var zone: TimeZone
        var stamp: DayEndBasis
    }

    /// The day end and zone of today's or yesterday's close when it was
    /// counted by a day-end setting older than the current one, as when a
    /// device that hadn't caught up closed it. One counted by a newer
    /// setting is left for when that setting arrives. Only the setting's
    /// stamp is compared: devices in different zones count by their own,
    /// and reworking each other's closes for it would never settle.
    private static func staleSyncedClose(new: Basis, now: Date,
                                         day read: ReadDay) throws -> (dayEnd: DayEnd, zone: TimeZone)? {
        let today = try DayBoundary.day(containing: now, dayEnd: new.dayEnd, timeZone: new.zone).day
        for day in [today.adding(days: -1), today].compactMap({ $0 }) {
            guard let countedBy = try read(day)?.close?.countedBy,
                  countedBy.changedAt < new.stamp.changedAt else { continue }
            return (countedBy.dayEnd, TimeZone(identifier: countedBy.timeZone) ?? new.zone)
        }
        return nil
    }

    /// The days the move changes, worked out again, not yet written.
    private static func refile(from old: (dayEnd: DayEnd, zone: TimeZone), to new: Basis, settings: UserSettings,
                               now: Date, day read: ReadDay) throws -> [DayRecord] {
        let oldToday = try DayBoundary.day(containing: now, dayEnd: old.dayEnd, timeZone: old.zone).day
        let newToday = try DayBoundary.day(containing: now, dayEnd: new.dayEnd, timeZone: new.zone).day
        let first = min(oldToday, newToday).dayNumber - 1
        let days = (first...max(oldToday, newToday).dayNumber).compactMap(DayKey.init(dayNumber:))
        // A day from a newer version of the app is left as it is.
        let stored = try days.compactMap(read)
        let refiled = try DayLedger.refiling(stored, dayEnd: new.dayEnd, timeZone: new.zone).map { record in
            if record.day == days.first {
                // The closed day the moved boundary touches.
                return try moving(record, from: old, to: new, settings: settings, day: read)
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

    /// `record`'s close, if it has one not yet counted by `new`, worked out
    /// again from the day end it names (or, for a close from before
    /// `countedBy`, from `old`), and stamped with `new`. Its end moves to
    /// the new one. Its start moves only if the day before is already
    /// counted by `new` (another device worked it out); otherwise the day
    /// before stays as it ended, and so does the start.
    private static func moving(_ record: DayRecord, from old: (dayEnd: DayEnd, zone: TimeZone), to new: Basis,
                               settings: UserSettings, day read: ReadDay) throws -> DayRecord {
        guard let close = record.close, !isCounted(close, by: new.stamp) else { return record }
        let from = close.countedBy.flatMap { countedBy in
            TimeZone(identifier: countedBy.timeZone).map { (dayEnd: countedBy.dayEnd, zone: $0) }
        } ?? old
        let closed = try DayBoundary.interval(of: record.day, dayEnd: from.dayEnd, timeZone: from.zone)
        var moved = try DayBoundary.interval(of: record.day, dayEnd: new.dayEnd, timeZone: new.zone)
        let dayBefore = try record.day.adding(days: -1).flatMap(read)?.close
        if !(dayBefore.map { isCounted($0, by: new.stamp) } ?? false) {
            moved.start = closed.start
        }
        var result = DayProgress.movingBounds(of: record, closed: closed, to: moved, settings: settings)
        result.close?.countedBy = new.stamp
        return result
    }

    /// Whether `close` is already counted by the day end and zone in
    /// `basis`, or by a later change of the setting that hasn't reached this
    /// device yet: then it is left as it is.
    private static func isCounted(_ close: DayClose, by basis: DayEndBasis) -> Bool {
        guard let countedBy = close.countedBy else { return false }
        if countedBy.changedAt != basis.changedAt { return countedBy.changedAt > basis.changedAt }
        return countedBy.dayEnd == basis.dayEnd && countedBy.timeZone == basis.timeZone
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
