// AppModel.swift
import Foundation
import Observation
import SharedKit

/// Everything screens read, from the store, and the writes they ask for.
/// Screens take it from the environment (`@Environment(AppModel.self)`) and
/// stay free of storage and network code. It reloads when the store
/// announces a change, so a commit an extension counts shows at once, and
/// when the time passes a moment screens change at, so they keep up while
/// the app stays open.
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

    /// The day records screens show: today's, and the earlier ones since
    /// the user last started fresh (`StartFresh`), if they did.
    /// `snapshot.days` still holds the hidden ones.
    private(set) var days: [DayRecord] = []
    /// Today: its day key and when it starts and ends.
    private(set) var todayInterval: DayInterval?
    /// What kind of day today is, by `kind(of:settings:subscription:now:)`.
    private(set) var todayKind: DayKind?
    /// Today's record, or an empty one if nothing has counted yet.
    private(set) var today: DayRecord?
    /// Today's counted commits, by the current settings.
    private(set) var todayCount: Int?
    private(set) var isGoalMet: Bool?
    /// The current, longest and just-ended streaks. Today adds to the
    /// current one only on a counting day whose goal is met: a day off or a
    /// lapsed day neither adds to nor ends a streak.
    private(set) var streaks: StreakSummary?
    /// This year's total and the days it is averaged over, today's count so
    /// far included; `nil` while today's count is unknown.
    private(set) var year: Stats.YearSoFar?
    private(set) var pass: PassAvailability?

    /// iCloud sync's status, for Settings' note. It follows the sync engine
    /// (`CloudSyncStatusModel`), not the store, so a screen that reads it
    /// redraws when it changes.
    var iCloudStatus: CloudSyncStatus { iCloud.status() }

    let source: AppDataSource
    /// iCloud sync: the app's, or one that stands still on a fixture
    /// (`iCloudStatus(_:)`), where sync never runs.
    var iCloud: ICloudSync
    /// Waits for the clock; tests pass one that returns at once.
    private let sleep: Sleep
    /// Wakes `keepTime` early, to work out its wait again. Set while it
    /// sleeps.
    private var reschedule: (() -> Void)?

    typealias Sleep = @MainActor (Duration) async throws -> Void

    init(source: AppDataSource, iCloud: ICloudSync = .live,
         sleep: @escaping Sleep = { try await Task.sleep(for: $0) }) {
        self.source = source
        self.iCloud = iCloud
        self.sleep = sleep
        load { FirstScreen.decide($0) }
    }

    // MARK: Reading

    var timeZone: TimeZone { source.timeZone }
    var settings: UserSettings { snapshot.settings }
    var goal: Int { settings.goal.value }
    var subscription: SubscriptionState? { snapshot.subscription }
    /// The subscription's plan: a fixture's, or what the subscription
    /// service last read, which isn't in the store. Nil while unknown, as
    /// offline before the first answer, and when there's no plan.
    var plan: CurrentPlan? { snapshot.plan ?? Subscriptions.shared.plan }
    var device: DeviceSetup? { snapshot.device }
    var deviceMarkers: DeviceMarkers { snapshot.deviceMarkers }
    var syncedMarkers: SyncedMarkers { snapshot.syncedMarkers }
    var passUses: [PassUse] { snapshot.passUses }
    /// Linked accounts, without removed ones.
    var accounts: [LinkedAccount] { snapshot.activeAccounts }
    /// The problem screen to show in place of the tabs, if any.
    var problem: Problem? { Problem.current(snapshot) }
    /// The current streak's length: 0 when there is none, `nil` while the
    /// model can't say which day it is.
    var streak: Int? { streaks.map { $0.current?.length ?? 0 } }

    /// What kind of day `day` is while it is still open at `now`: the kind
    /// a day closes with (`DayProgress.kind`), with the subscription lapsed
    /// when it has ended by `now` by the lock's reading
    /// (`SubscriptionLapse`). A day the subscription ends partway through
    /// turns lapsed then, as the lock unlocks then, and closes lapsed.
    static func kind(of day: DayKey, settings: UserSettings, subscription: SubscriptionState?,
                     now: Date) -> DayKind {
        DayProgress.kind(of: day, settings: settings,
                         subscriptionLapsed: SubscriptionLapse.hasEnded(subscription, at: now))
    }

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

    /// Changes this device's setup, such as the picked apps, and saves it.
    /// The setup carries no change times to merge by, so the store refuses
    /// a copy that something else changed since the model read it
    /// (`StoreSource.ChangedElsewhere`): then this reads it again and
    /// applies the change once more on top, so no screen has to. Any other
    /// failure, or a second refusal, is thrown.
    func changeDevice(_ change: (inout DeviceSetup) -> Void) throws {
        do {
            try save(.device(changed(change)))
        } catch is StoreSource.ChangedElsewhere {
            reload()
            try save(.device(changed(change)))
        }
    }

    /// The device's setup is made on first launch; nothing can change it
    /// before.
    struct NoDeviceSetup: Error {}

    private func changed(_ change: (inout DeviceSetup) -> Void) throws -> DeviceSetup {
        guard var device else { throw NoDeviceSetup() }
        change(&device)
        return device
    }

    /// Onboarding or the second-device flow is done: show what the data
    /// says, which is the tabs.
    func finishSetup() throws {
        try source.save(.setupFinished)
        load { FirstScreen.decide($0) }
    }

    /// Syncs with iCloud again after the user deleted Shipped's data there,
    /// sending this device's data up again.
    func resumeICloudSync() async {
        await iCloud.resumeAfterDeletion()
    }

    /// Syncs this device's data with the iCloud account it is signed in to
    /// now, though Shipped last synced with another one (#106).
    func mergeICloudAccounts() async {
        await iCloud.mergeIntoCurrentAccount()
    }

    /// Catches up and decides the lock, as on returning to the foreground,
    /// then reloads.
    func refresh() async {
        await source.refresh()
        reload()
    }

    /// Reloads each time the store announces a change, and moves `now` on
    /// each time the clock passes a moment screens change at, until the
    /// task is cancelled. The root view runs it.
    func watchChanges() async {
        async let clock: Void = keepTime()
        async let clockChanges: Void = followClockChanges()
        for await _ in source.changes() {
            reload()
        }
        _ = await (clock, clockChanges)
    }

    /// Moves `now`, and what depends on it, on at each `nextTick`, while
    /// nothing in the store changes. A fixture's clock stands still, so its
    /// ticks change nothing. Returns when cancelled, or when `sleep` throws
    /// on its own.
    func keepTime() async {
        while !Task.isCancelled {
            tick()
            let wait = Self.nextTick(after: now, today: todayInterval).timeIntervalSince(now) + Self.tickMargin
            var rescheduled = false
            let sleeping = Task { try await sleep(.seconds(wait)) }
            reschedule = {
                rescheduled = true
                sleeping.cancel()
            }
            let slept = await withTaskCancellationHandler {
                await sleeping.result
            } onCancel: {
                sleeping.cancel()
            }
            reschedule = nil
            if case .failure = slept, !rescheduled { return }
        }
    }

    /// When the user sets the clock or the time zone changes, the next
    /// tick is no longer where it was: work it out again.
    private func followClockChanges() async {
        await withDiscardingTaskGroup { group in
            for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
                group.addTask { @MainActor in
                    for await _ in NotificationCenter.default.notifications(named: name) {
                        NSTimeZone.resetSystemTimeZone()
                        self.reschedule?()
                    }
                }
            }
        }
    }

    /// Past each tick, so a clock that runs a little behind the sleep's
    /// still reads the new side of it.
    static let tickMargin: TimeInterval = 1

    /// The next moment screens may change at, after `time`: the next
    /// quarter hour on the clock, or the next quarter hour counted back
    /// from today's end, whichever comes first. The first catches the hours
    /// Today's lines change at (4 AM, noon, 5 PM), since every time zone's
    /// offset from UTC is a whole number of quarter hours. The second
    /// catches the day's end, which can fall on any minute, and any moment
    /// a whole number of quarter hours before it, such as the day's last
    /// three hours.
    static func nextTick(after time: Date, today: DayInterval?) -> Date {
        let quarter: TimeInterval = 15 * 60
        let seconds = time.timeIntervalSinceReferenceDate
        let onTheClock = Date(timeIntervalSinceReferenceDate: (seconds / quarter).rounded(.down) * quarter + quarter)
        guard let today, today.end > time else { return onTheClock }
        let quartersBeforeEnd = (today.end.timeIntervalSince(time) / quarter).rounded(.up) - 1
        return min(onTheClock, today.end.addingTimeInterval(-quartersBeforeEnd * quarter))
    }

    /// Reads the source's clock and works out again what depends on the
    /// time, without reading the store: a change there reloads on its own.
    private func tick() {
        let time = source.now
        guard time != now else { return }
        now = time
        derive()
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
        let interval = try? DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone)
        // Today shows even when it falls before the marker, as after flying
        // west: the lock counts it.
        let shown = snapshot.days.filter {
            $0.day == interval?.day || !StartFresh.hides($0.day, markers: snapshot.syncedMarkers)
        }
        if shown != days { days = shown }
        let record = interval.map { interval in
            shown.last(where: { $0.day == interval.day }) ?? DayRecord(day: interval.day)
        }
        // A new day end moves the next tick.
        if interval?.end != todayInterval?.end { reschedule?() }
        todayInterval = interval
        today = record
        todayKind = interval.map {
            Self.kind(of: $0.day, settings: settings, subscription: snapshot.subscription, now: now)
        }
        todayCount = record.flatMap { try? DayProgress.counted($0, settings: settings, timeZone: timeZone) }
        // The funnel's activation, whatever is showing; on the real store only.
        if source is StoreSource, let todayCount { GoShipActivation.live.counted(todayCount) }
        isGoalMet = record.flatMap { try? DayProgress.isGoalMet($0, settings: settings, timeZone: timeZone) }
        let todayMet = isGoalMet == true && todayKind == .counting
        if let interval {
            streaks = Streaks.summary(days: days, today: interval.day, todayMet: todayMet,
                                      countingDays: settings.countingDays.value,
                                      endedSeen: snapshot.syncedMarkers.streakEndedSeen.value)
            year = todayCount.map { counted in
                let today = Stats.Today(day: interval.day, counted: counted, goal: settings.goal.value)
                return Stats.yearSoFar(days: days, today: today)
            }
        } else {
            streaks = nil
            year = nil
        }
        pass = try? PassRules.availability(uses: snapshot.passUses, now: now,
                                           dayEnd: settings.dayEnd.value, timeZone: timeZone)
    }
}

extension AppModel {
    /// What the model reads from iCloud sync and asks of it.
    struct ICloudSync: Sendable {
        /// The status now. One that reads an observable value is followed
        /// as the live one is.
        var status: @MainActor @Sendable () -> CloudSyncStatus
        /// Whether iCloud has answered once this launch, with its data or
        /// with a reason this device works alone. A new device waits a
        /// little for it before showing onboarding (#106).
        var hasAnswered: @MainActor @Sendable () -> Bool
        var resumeAfterDeletion: @MainActor @Sendable () async -> Void
        var mergeIntoCurrentAccount: @MainActor @Sendable () async -> Void

        /// `CloudSync`. It never runs on a fixture or under tests
        /// (`CloudSync.mayRunHere`), where its status stays `.starting`,
        /// nothing is waited for, and resuming or merging does nothing.
        static let live = ICloudSync(
            status: { CloudSyncStatusModel.shared.status },
            hasAnswered: { !CloudSync.mayRunHere || CloudSyncStatusModel.shared.hasAnswered },
            resumeAfterDeletion: { await CloudSync.shared.resumeAfterICloudDeletion() },
            mergeIntoCurrentAccount: { await CloudSync.shared.mergeIntoCurrentAccount() }
        )

        #if DEBUG
        /// A status that stays as it is until resuming or merging turns it
        /// on, for scenes, previews and tests. It has answered.
        @MainActor
        static func fixed(_ status: CloudSyncStatus) -> ICloudSync {
            let fixed = FixedICloudStatus(status)
            return ICloudSync(status: { fixed.status }, hasAnswered: { true },
                              resumeAfterDeletion: { fixed.status = .on },
                              mergeIntoCurrentAccount: { fixed.status = .on })
        }
        #endif
    }
}

#if DEBUG
/// `ICloudSync.fixed`'s status. At file scope: `@Observable`'s extension
/// can't reach a private nested type.
@MainActor
@Observable
private final class FixedICloudStatus {
    var status: CloudSyncStatus
    init(_ status: CloudSyncStatus) { self.status = status }
}
#endif
