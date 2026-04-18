// AppDelegate.swift
import UIKit
import UserNotifications
import SharedKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    let appState = AppState()
    private lazy var dedupRing = DedupRing(appGroup: AppGroupStorage.defaultAppGroup)
    private lazy var shield = ShieldController()
    private lazy var backend = BackendClient()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Background-only push; no user alert prompt required.
        application.registerForRemoteNotifications()
        BackgroundRefresh.register(storage: appState.storage,
                                    keychain: appState.keychain,
                                    tokenManager: appState.tokenManager)
        return true
    }

    // MARK: - APNs registration

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        appState.storage.apnsToken = token
        Task { @MainActor in
            let githubToken = (try? await appState.tokenManager.currentAccessToken())
            try? await backend.registerDevice(apnsToken: token,
                                              installationIds: appState.storage.installationIds,
                                              githubToken: githubToken)
        }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        #if DEBUG
        print("APNs registration failed: \(error)")
        #endif
    }

    // MARK: - Silent push

    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        guard let ev = decodeEvent(from: userInfo) else {
            completionHandler(.noData)
            return
        }
        guard !dedupRing.contains(ev.id) else {
            completionHandler(.noData)
            return
        }
        dedupRing.remember(ev.id)

        let storage = appState.storage
        guard let login = storage.userLogin else {
            completionHandler(.noData)
            return
        }

        // Roll over if we're on a new local day.
        var progress = storage.dailyProgress
        if !progress.isSameLocalDay(as: Date()) {
            progress.reset(to: Date())
        }

        let unlocked = EventApplier.apply(
            ev,
            goal: storage.goal,
            filter: storage.filter,
            progress: &progress,
            userLogin: login
        )

        storage.dailyProgress = progress

        // Single source of truth for shield state — clears if goal met,
        // re-applies if not.
        shield.sync(storage: storage)

        Task { @MainActor in
            appState.refreshFromStorage()
            completionHandler(unlocked ? .newData : .noData)
        }
    }

    // MARK: - Helpers

    private func decodeEvent(from userInfo: [AnyHashable: Any]) -> EventDescriptor? {
        guard let ev = userInfo["ev"] else { return nil }
        do {
            let data = try JSONSerialization.data(withJSONObject: ev)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(EventDescriptor.self, from: data)
        } catch {
            return nil
        }
    }
}
