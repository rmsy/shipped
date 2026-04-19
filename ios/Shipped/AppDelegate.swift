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
        DeviceActivityScheduler.rescheduleDailyInterval(
            minutesAfterLocalMidnight: appState.storage.resetTimeOfDayMinutes
        )
        return true
    }

    // MARK: - APNs registration

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        appState.storage.apnsToken = token
        Task { @MainActor in
            await Registrar.registerCurrentDevice(
                storage: appState.storage,
                tokenManager: appState.tokenManager,
                backend: backend
            )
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
        guard let ev = EventDescriptor.decode(fromUserInfo: userInfo),
              dedupRing.remember(ev.id) else {
            completionHandler(.noData)
            return
        }

        let storage = appState.storage
        guard let login = storage.userLogin else {
            completionHandler(.noData)
            return
        }

        let boundary = GitHubClient.mostRecentResetBoundary(
            resetMinutesPastMidnight: storage.resetTimeOfDayMinutes
        )
        var progress = storage.dailyProgress
        if progress.date != boundary {
            progress.reset(at: boundary)
        }

        let unlocked = EventApplier.apply(
            ev,
            goal: storage.goal,
            filter: storage.filter,
            progress: &progress,
            userLogin: login
        )

        storage.dailyProgress = progress
        shield.sync(storage: storage)

        Task { @MainActor in
            appState.refreshFromStorage()
            completionHandler(unlocked ? .newData : .noData)
        }
    }
}
