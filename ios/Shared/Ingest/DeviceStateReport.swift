// DeviceStateReport.swift
import Foundation

/// Tells the Worker this device's state after an arrival, when it changed:
/// "goal met until" the day end once today's goal is met (withdrawn when a
/// raised goal is no longer met), the commits left, and the push mode. The
/// state the Worker last accepted is kept (`DeviceMarkers.reportedState`),
/// so a failed call is sent again at the next arrival.
enum DeviceStateReport {
    /// The state to report now.
    static func current(store: SharedStore, now: Date, timeZone: TimeZone,
                        notificationsAllowed: Bool) throws -> DeviceStateRequest {
        let settings = try store.read(.settings)
        let device = try store.read(.deviceSetup)
        let interval = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone)
        var today = try store.read(.day(interval.day))
        // Today's commits decide, as in the lock decision, even if a time
        // zone move left it closed.
        today.close = nil
        let counted = try DayProgress.counted(today, settings: settings, timeZone: timeZone)
        let met = counted >= settings.goal.value
        let notifies = device.notifyOnThisDevice && notificationsAllowed
        return DeviceStateRequest(deviceId: device.deviceID,
                                  pushMode: notifies ? PushMode(settings.notifications.value) : .never,
                                  goalMetUntil: met ? interval.end : nil,
                                  commitsLeft: max(settings.goal.value - counted, 0))
    }

    /// Sends the current state if the Worker hasn't accepted it yet. Returns
    /// whether it sent. Throws if the call fails, leaving the state to send
    /// next time.
    @discardableResult
    static func sendIfChanged(store: SharedStore, keys: [LinkKey], now: Date, timeZone: TimeZone,
                              notificationsAllowed: Bool,
                              send: (DeviceStateRequest, [LinkKey]) async throws -> Void) async throws -> Bool {
        guard !keys.isEmpty else { return false }
        let state = try current(store: store, now: now, timeZone: timeZone,
                                notificationsAllowed: notificationsAllowed)
        guard try store.read(.deviceMarkers).reportedState != state else { return false }
        try await send(state, keys)
        try store.update(.deviceMarkers) { $0.reportedState = state }
        return true
    }

    /// The report running last in this process, which the next one waits
    /// for, so two arrivals can't send their states out of order.
    private static let latest = Locked<Task<Void, Never>?>(nil)

    /// The same with this process's client and link keys, one report at a
    /// time. Quiet: a failure is tried again at the next arrival.
    static func sendIfChanged(store: SharedStore) async {
        let report = latest.withLock { latest -> Task<Void, Never> in
            let previous = latest
            let next = Task {
                await previous?.value
                await sendNow(store: store)
            }
            latest = next
            return next
        }
        await report.value
    }

    private static func sendNow(store: SharedStore) async {
        guard let client = Ingest.client,
              let settings = try? store.read(.settings),
              let device = try? store.read(.deviceSetup),
              let allKeys = try? Ingest.linkKeys() else { return }
        let keys = Ingest.presented(settings, keys: allKeys).map(\.key)
        guard !keys.isEmpty else { return }
        // Asking iOS is a call to another process: only when it matters.
        let allowed = device.notifyOnThisDevice ? await Ingest.notificationsAllowed() : false
        _ = try? await sendIfChanged(store: store, keys: keys, now: Date(), timeZone: .current,
                                     notificationsAllowed: allowed, send: client.reportState)
    }
}

extension PushMode {
    /// The user's notification choice, on the wire.
    init(_ choice: NotificationChoice) {
        switch choice {
        case .everyCommit: self = .everyCommit
        case .bigMoments: self = .bigMoments
        case .never: self = .never
        }
    }
}
