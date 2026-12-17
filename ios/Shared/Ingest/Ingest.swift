// Ingest.swift
import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// What the push, the catch-up and the device state call share: the
/// Worker client this process uses, the store, and this device's link keys.
public enum Ingest {
    /// The most link keys one call may carry (the contract's limit).
    static let maxLinkKeys = 10

    private static let configuredClient = Locked<WorkerClient?>(nil)

    /// The Worker client this process's catch-ups and device state calls
    /// use. The app sets it once at launch, with App Check. Until it is set,
    /// neither calls the Worker.
    public static var client: WorkerClient? {
        get { configuredClient.withLock { $0 } }
        set { configuredClient.withLock { $0 = newValue } }
    }

    /// Tells the Worker this device's state if it changed since the Worker
    /// last accepted it: for a change that isn't an arrival, such as a new
    /// goal, day end or days off. Quiet, and one report at a time with the
    /// arrivals' own: a failure is sent again at the next arrival. Does
    /// nothing until `client` is set.
    public static func reportState(store: SharedStore) async {
        await DeviceStateReport.sendIfChanged(store: store)
    }

    /// Opens the store, with the widget reload installed (#126), so a
    /// commit that counts reaches the widgets from whichever process took
    /// it in.
    static func openStore() throws -> SharedStore {
        let store = try SharedStore.open()
        WidgetRefresh.install(on: store)
        return store
    }

    /// This device's link keys, from the keychain (#102).
    static func linkKeys() throws -> [GitHubUserID: LinkKey] {
        try LinkKeyStore().allKeys()
    }

    /// The keys to present: one for each linked account not removed, in the
    /// settings' order, at most `maxLinkKeys`. An account that needs
    /// reconnecting is still asked for, since the Worker says when it works
    /// again.
    static func presented(_ settings: UserSettings,
                          keys: [GitHubUserID: LinkKey]) -> [(account: GitHubUserID, key: LinkKey)] {
        let accounts = LockDecision.linkedAccounts(settings).map(\.id)
        let pairs = accounts.compactMap { id in keys[id].map { (account: id, key: $0) } }
        return Array(pairs.prefix(maxLinkKeys))
    }

    /// Whether iOS lets Shipped show notifications.
    static func notificationsAllowed() async -> Bool {
        #if canImport(UserNotifications)
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
        #else
        return false
        #endif
    }
}
