// AppModel.swift
import Foundation
import Observation
import SharedKit

/// Everything screens read, from the store, and the writes they ask for.
/// Screens take it from the environment (`@Environment(AppModel.self)`) and
/// stay free of storage and network code. It reloads when the store
/// announces a change, so a commit an extension counts shows at once.
///
/// What it works out from the records uses SharedKit's pure functions, once
/// per load. While one of those is still a stub, the value it gives is `nil`.
@MainActor
@Observable
final class AppModel {
    private(set) var snapshot: AppSnapshot = .empty
    /// The time the snapshot was read at, from the source's clock.
    private(set) var now: Date = .distantPast
    private(set) var screen: FirstScreen = .onboarding
    /// Why the last load failed, if it did; the snapshot is then the last
    /// one read, or empty if none was.
    private(set) var loadError: Error?

    /// Today: its day key and when it starts and ends.
    private(set) var todayInterval: DayInterval?
    /// Today's record, or an empty one if nothing has counted yet.
    private(set) var today: DayRecord?
    /// Today's counted commits, by the current settings.
    private(set) var todayCount: Int?
    private(set) var isGoalMet: Bool?
    private(set) var streak: Int?
    private(set) var pass: PassAvailability?

    let source: AppDataSource

    init(source: AppDataSource) {
        self.source = source
        load { FirstScreen.decide($0) }
    }

    // MARK: Reading

    var timeZone: TimeZone { source.timeZone }
    var settings: UserSettings { snapshot.settings }
    var goal: Int { settings.goal.value }
    var subscription: SubscriptionState? { snapshot.subscription }
    var device: DeviceSetup? { snapshot.device }
    var deviceMarkers: DeviceMarkers { snapshot.deviceMarkers }
    var syncedMarkers: SyncedMarkers { snapshot.syncedMarkers }
    var passUses: [PassUse] { snapshot.passUses }
    var days: [DayRecord] { snapshot.days }
    /// Linked accounts, without removed ones.
    var accounts: [LinkedAccount] { snapshot.activeAccounts }
    /// The problem screen to show in place of the tabs, if any.
    var problem: Problem? { Problem.current(snapshot) }

    // MARK: Changing

    /// Reads the store again.
    func reload() {
        let current = screen
        load { FirstScreen.next(after: current, $0) }
    }

    /// Writes a change through the store, then reloads.
    func save(_ change: StoreChange) throws {
        try source.save(change)
        reload()
    }

    /// Onboarding or the second-device flow is done: show what the data
    /// says, which is the tabs.
    func finishSetup() throws {
        try source.save(.setupFinished)
        load { FirstScreen.decide($0) }
    }

    /// Catches up and decides the lock, as on returning to the foreground,
    /// then reloads.
    func refresh() async {
        await source.refresh()
        reload()
    }

    /// Reloads each time the store announces a change, until the task is
    /// cancelled. The root view runs it.
    func watchChanges() async {
        for await _ in source.changes() {
            reload()
        }
    }

    /// Reads the source and works out what screens show, assigning only
    /// what changed so screens that read nothing new don't redraw. A failed
    /// read keeps what was shown, so a store busy in another process never
    /// sends a set-up user back to onboarding.
    private func load(screen decide: (AppSnapshot) -> FirstScreen) {
        let loaded: AppSnapshot
        do {
            loaded = try source.load()
        } catch {
            loadError = error
            return
        }
        loadError = nil
        let time = source.now
        let changed = loaded != snapshot || time != now
        if loaded != snapshot { snapshot = loaded }
        if time != now { now = time }
        let next = decide(loaded)
        if next != screen { screen = next }
        if changed { derive() }
    }

    private func derive() {
        let settings = snapshot.settings
        let days = snapshot.days
        let interval = try? DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone)
        let record = interval.map { interval in
            days.last(where: { $0.day == interval.day }) ?? DayRecord(day: interval.day)
        }
        todayInterval = interval
        today = record
        todayCount = record.flatMap { try? DayProgress.counted($0, settings: settings, timeZone: timeZone) }
        isGoalMet = record.flatMap { try? DayProgress.isGoalMet($0, settings: settings, timeZone: timeZone) }
        streak = interval.map { interval in
            Streaks.summary(days: days, today: interval.day, todayMet: isGoalMet == true,
                            countingDays: settings.countingDays.value,
                            endedSeen: snapshot.syncedMarkers.streakEndedSeen.value).current?.length ?? 0
        }
        pass = try? PassRules.availability(uses: snapshot.passUses, now: now,
                                           dayEnd: settings.dayEnd.value, timeZone: timeZone)
    }
}
