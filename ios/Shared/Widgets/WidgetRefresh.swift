// WidgetRefresh.swift
import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Reloads the widgets when what they show changes: today's progress, the
/// goal, the kind of day or the lock's reason. It runs in whichever process
/// wrote, from the store's after-write hook, so a commit a push counts with
/// the app closed still reaches the Lock Screen. Widgets also move to the
/// next day by their timeline, without it.
///
/// `SharedStore.open(appGroup:)` installs it on the app group's store, so
/// every process that writes there has it. A store opened on another folder
/// (in tests) has none unless it is installed: `WidgetRefresh.install(on:)`.
///
/// A write to today's record or the device markers that leaves today's face
/// as it was (a catch-up marker, a commit a filter leaves out) reloads
/// nothing, since a widget's reloads are budgeted. A change to the settings
/// or to an earlier day always reloads: either can change the streak.
/// After another process writes, this one no longer knows what the widgets
/// show, so its next write reloads.
public final class WidgetRefresh: @unchecked Sendable {
    private weak var store: SharedStore?
    private let now: @Sendable () -> Date
    private let timeZone: @Sendable () -> TimeZone
    private let reload: @Sendable () -> Void
    /// Today's face the widgets were last reloaded with; `nil` when this
    /// process doesn't know: before its first reload, and after another
    /// process wrote.
    private let shown = Locked<WidgetModel?>(nil)

    init(store: SharedStore, now: @escaping @Sendable () -> Date, timeZone: @escaping @Sendable () -> TimeZone,
         reload: @escaping @Sendable () -> Void) {
        self.store = store
        self.now = now
        self.timeZone = timeZone
        self.reload = reload
    }

    /// Reloads every widget after each write to `store` that changes what
    /// they show. Installing it again on the same store does nothing.
    public static func install(on store: SharedStore) {
        install(on: store, now: { Date() }, timeZone: { .current }, reload: reloadAllWidgets)
    }

    static func install(on store: SharedStore, now: @escaping @Sendable () -> Date,
                        timeZone: @escaping @Sendable () -> TimeZone, reload: @escaping @Sendable () -> Void) {
        let isNew = installed.withLock { $0.insert(store.directory.path).inserted }
        guard isNew else { return }
        let refresh = WidgetRefresh(store: store, now: now, timeZone: timeZone, reload: reload)
        store.addAfterWriteHook { refresh.storeDidWrite($0) }
        // Kept for the life of the process, as the store is.
        _ = NotificationCenter.default.addObserver(forName: SharedStore.didChange, object: nil,
                                                   queue: nil) { [weak store] notification in
            guard let store, (notification.object as AnyObject?) === store,
                  SharedStore.Change(notification)?.origin == .otherProcess else { return }
            refresh.forgetShown()
        }
    }

    /// Another process wrote, and may have reloaded the widgets with a face
    /// this one hasn't seen.
    func forgetShown() {
        shown.withLock { $0 = nil }
    }

    /// The folders of the stores it was installed on, in this process.
    /// `SharedStore.open` gives one store per folder.
    private static let installed = Locked<Set<String>>([])

    private static let reloadAllWidgets: @Sendable () -> Void = {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// Runs after each write this process makes, on the thread that wrote.
    func storeDidWrite(_ change: SharedStore.Change) {
        guard !change.days.isEmpty || change.mayInclude(StoreKey<UserSettings>.settings)
            || change.mayInclude(StoreKey<DeviceMarkers>.deviceMarkers), let store else { return }
        // A face that can't be read reloads anyway: the widget shows what
        // it can.
        let face = try? face(of: store)
        let earlierDay = face.map { face in change.days.contains { $0 != face.day } } ?? false
        let settings = change.mayInclude(StoreKey<UserSettings>.settings)
        let changed = shown.withLock { shown -> Bool in
            let changed = face == nil || earlierDay || settings || face != shown
            shown = face
            return changed
        }
        if changed { reload() }
    }

    /// Today's face: the model from only the values a write can change
    /// without a day passing (the settings, today's record and the last
    /// lock decision). Its streak counts today alone, which is enough to
    /// see today's goal met; earlier days reload on their own.
    func face(of store: SharedStore) throws -> WidgetModel {
        let now = now()
        let timeZone = timeZone()
        let settings: UserSettings = try store.read(.settings)
        let today = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day
        let record: DayRecord = try store.read(.day(today))
        let markers: DeviceMarkers = try store.read(.deviceMarkers)
        let input = WidgetInput(settings: settings, days: [record], lastLock: markers.lastLock)
        return try WidgetModel.make(input, at: now, timeZone: timeZone)
    }
}
