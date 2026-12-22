// WidgetModel.swift
import Foundation

/// What Shipped's widgets show: today's progress toward the goal, the
/// streak and the latest commits. The Lock Screen widgets (#126) and the Home Screen widgets (#127)
/// both draw from it.
///
/// Pure: the values come in as a `WidgetInput`, and the time and zone are
/// passed in. Counting and streaks come from `DayProgress` and `Streaks`, so
/// a widget never disagrees with Today.
public struct WidgetModel: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// Setup isn't finished on this device, Screen Time access is off or
        /// the picked apps can't be read: there is something to do in
        /// Shipped before it can lock.
        case notSetUp
        /// The subscription ended after Apple's grace period: apps stay
        /// unlocked and the streak waits.
        case subscriptionEnded
        /// Today doesn't count. `counted` is today's progress all the same.
        case dayOff(counted: Int)
        /// A counting day: today's progress and the goal in effect now.
        case counting(counted: Int, goal: Int)
    }

    public var state: State
    /// Whether today's goal is met on a counting day, by `DayProgress`.
    public var isGoalMet: Bool
    /// Whether the apps are open before the goal is met, on a counting day,
    /// as during an emergency pass: then meeting it unlocks nothing.
    public var appsAlreadyOpen: Bool
    /// The current streak in days, today included once its goal is met; 0
    /// when there is none.
    public var streak: Int
    /// The day shown.
    public var day: DayKey
    /// When that day ends: past it, the widget needs a new model.
    public var dayEnds: Date
    /// The day's latest counted commits, newest first, at most
    /// `recentLimit`; empty unless the state shows progress.
    public var recent: [WidgetCommit]

    /// How many of the latest commits a model keeps: the medium Today
    /// widget's rows.
    public static let recentLimit = 3

    public init(state: State, isGoalMet: Bool = false, appsAlreadyOpen: Bool = false, streak: Int, day: DayKey,
                dayEnds: Date, recent: [WidgetCommit] = []) {
        self.state = state
        self.isGoalMet = isGoalMet
        self.appsAlreadyOpen = appsAlreadyOpen
        self.streak = streak
        self.day = day
        self.dayEnds = dayEnds
        self.recent = recent
    }

    /// Today's commits; `nil` unless the state shows progress.
    public var counted: Int? {
        switch state {
        case .counting(let counted, _), .dayOff(let counted): return counted
        case .notSetUp, .subscriptionEnded: return nil
        }
    }

    /// How much is left before the goal is met; `nil` unless it is a
    /// counting day.
    public var remaining: Int? {
        guard case .counting(let counted, let goal) = state else { return nil }
        return max(goal - counted, 0)
    }

    /// How far today is toward the goal, from 0 to 1; `nil` unless it is a
    /// counting day. Past the goal it stays at 1.
    public var fractionOfGoal: Double? {
        guard case .counting(let counted, let goal) = state, goal > 0 else { return nil }
        return min(Double(counted) / Double(goal), 1)
    }
}

/// One of the day's counted commits, as the medium Today widget lists it.
public struct WidgetCommit: Equatable, Sendable {
    /// The first line of its message, from the day's record on the device;
    /// `nil` when the record has none.
    public var line: String?
    /// When it counted: it landed, or under "Any branch" was first pushed.
    public var countedAt: Date

    public init(line: String?, countedAt: Date) {
        self.line = line
        self.countedAt = countedAt
    }
}

/// The store's values a `WidgetModel` is worked out from.
public struct WidgetInput: Equatable, Sendable {
    public var settings: UserSettings
    /// The day records, in any order. Only today's is needed for progress;
    /// the streak needs the ones before it.
    public var days: [DayRecord]
    /// The last lock decision (`DeviceMarkers.lastLock`): it says whether
    /// setup is finished and whether the subscription ended.
    public var lastLock: LockOutcome?
    /// The synced markers: the start-fresh one hides the days before it.
    public var syncedMarkers: SyncedMarkers

    public init(settings: UserSettings, days: [DayRecord], lastLock: LockOutcome?,
                syncedMarkers: SyncedMarkers = SyncedMarkers()) {
        self.settings = settings
        self.days = days
        self.lastLock = lastLock
        self.syncedMarkers = syncedMarkers
    }

    /// The day records without those from before the user started fresh
    /// (`StartFresh`): what the streak and the week are worked out from.
    /// Today's own progress reads `days`, so it counts even when the day it
    /// is falls before the marker, as after flying west: the lock counts it.
    var visibleDays: [DayRecord] { StartFresh.visible(days, markers: syncedMarkers) }
}

/// A model and the moment a widget starts showing it.
public struct WidgetModelEntry: Equatable, Sendable {
    public var date: Date
    public var model: WidgetModel

    public init(date: Date, model: WidgetModel) {
        self.date = date
        self.model = model
    }
}

extension WidgetModel {
    /// The model at `now`.
    ///
    /// Whether setup is finished and whether the subscription ended come
    /// from the last lock decision, which works them out at every entry
    /// point; widgets never decide those themselves. Until a decision was
    /// ever made, having no linked GitHub account the App is installed for
    /// counts as not set up, as the lock counts it.
    /// Everything else comes from the records: a stale decision from an
    /// earlier day never hides today's progress.
    public static func make(_ input: WidgetInput, at now: Date, timeZone: TimeZone) throws -> WidgetModel {
        let settings = input.settings
        let interval = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone)
        func model(_ state: State, met: Bool = false, open: Bool = false, streak: Int = 0,
                   recent: [WidgetCommit] = []) -> WidgetModel {
            WidgetModel(state: state, isGoalMet: met, appsAlreadyOpen: open, streak: streak, day: interval.day,
                        dayEnds: interval.end, recent: recent)
        }

        switch input.lastLock?.reason {
        case .notSetUp, .screenTimeOff, .appsUnreadable:
            return model(.notSetUp)
        case .subscriptionEnded:
            return model(.subscriptionEnded)
        case nil where LockDecision.installedAccounts(settings).isEmpty:
            return model(.notSetUp)
        default:
            break
        }

        let record = input.days.first { $0.day == interval.day } ?? DayRecord(day: interval.day)
        let counted = try DayProgress.counted(record, settings: settings, timeZone: timeZone)
        let met = try DayProgress.isGoalMet(record, settings: settings, timeZone: timeZone)
        let streak = Streaks.summary(days: input.visibleDays, today: interval.day, todayMet: met,
                                     countingDays: settings.countingDays.value).current?.length ?? 0
        let recent = try DayProgress.countedCommits(record, settings: settings, timeZone: timeZone)
            .sorted { ($0.countedAt, $0.commit.id) > ($1.countedAt, $1.commit.id) }
            .prefix(recentLimit)
            .map { WidgetCommit(line: $0.commit.messageLine, countedAt: $0.countedAt) }
        if DayProgress.isCountingDay(interval.day, settings: settings) {
            // A day already closed keeps the goal it closed with, as its
            // count and "met" do.
            let goal = record.close?.goal ?? settings.goal.value
            // Only while the goal waits: a change no widget shows would
            // reload them for nothing.
            let open = !met && (input.lastLock?.appsAlreadyOpen(at: now) ?? false)
            return model(.counting(counted: counted, goal: goal), met: met, open: open, streak: streak, recent: recent)
        }
        return model(.dayOff(counted: counted), streak: streak, recent: recent)
    }

    /// The models from `now` to the end of the next day: what a widget's
    /// timeline holds. One starts when today ends, with today closed as the
    /// day end will close it, so the streak carries over or ends on time
    /// even if nothing runs then. While an emergency pass runs, another
    /// starts when it ends, for the same reason.
    public static func timeline(_ input: WidgetInput, from now: Date,
                                timeZone: TimeZone) throws -> [WidgetModelEntry] {
        let today = try make(input, at: now, timeZone: timeZone)
        var next = input
        if let index = input.days.firstIndex(where: { $0.day == today.day }) {
            let lapsed = input.lastLock?.reason == .subscriptionEnded
            next.days[index] = try DayProgress.closeDay(input.days[index], settings: input.settings,
                                                        timeZone: timeZone, closedAt: today.dayEnds,
                                                        subscriptionLapsed: lapsed)
        }
        // The lock's last decision ends at the day end too, except a running
        // pass, which ends sooner or can outlast the day it was used on.
        var changes: Set<Date> = [today.dayEnds]
        if let until = input.lastLock?.until, until > now { changes.insert(until) }
        let later = try changes.sorted().map { date in
            WidgetModelEntry(date: date, model: try make(date < today.dayEnds ? input : next, at: date,
                                                         timeZone: timeZone))
        }
        return [WidgetModelEntry(date: now, model: today)] + later
    }
}

extension WidgetInput {
    /// Reads what the widgets need from the store. A day from a newer
    /// version of the app is left out; the store reports it.
    public static func read(from store: SharedStore) throws -> WidgetInput {
        let settings: UserSettings = try store.read(.settings)
        let days = try store.dayKeys().compactMap { day -> DayRecord? in
            do {
                return try store.read(.day(day))
            } catch SharedStoreError.newerFormat {
                return nil
            }
        }
        let markers: DeviceMarkers = try store.read(.deviceMarkers)
        return WidgetInput(settings: settings, days: days, lastLock: markers.lastLock,
                           syncedMarkers: try store.read(.syncedMarkers))
    }
}
