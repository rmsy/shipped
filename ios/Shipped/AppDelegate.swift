// AppDelegate.swift
import UIKit
import UserNotifications
import Sentry
import SharedKit
import FirebaseCore
import FirebaseAppCheck

/// Picks the right App Check provider per build: App Attest on real hardware,
/// the debug provider for simulator/DEBUG builds (whose token must be
/// registered under Firebase Console → App Check → Apps → Manage debug tokens).
final class ShippedAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if DEBUG
        return AppCheckDebugProvider(app: app)
        #else
        return AppAttestProvider(app: app)
        #endif
    }
}

/// Mints an App Check token and attaches it as `X-Firebase-AppCheck`. If
/// minting fails (offline, App Attest transiently unavailable) we send the
/// request unauthenticated — the Worker will 401, which is the correct
/// outcome for an unattested client.
private let appCheckAuthorizer: RequestAuthorizer = { req in
    if let token = try? await AppCheck.appCheck().token(forcingRefresh: false) {
        req.setValue(token.token, forHTTPHeaderField: "X-Firebase-AppCheck")
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    let appState = AppState(authorizer: appCheckAuthorizer)
    private lazy var dedupRing = DedupRing(appGroup: AppGroupStorage.defaultAppGroup)
    private lazy var shield = ShieldController()
    private lazy var backend = BackendClient(authorizer: appCheckAuthorizer)

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Order matters: setAppCheckProviderFactory MUST run before
        // FirebaseApp.configure(), otherwise the default (no) provider is
        // installed and App Check tokens won't mint.
        AppCheck.setAppCheckProviderFactory(ShippedAppCheckProviderFactory())
        FirebaseApp.configure()

        SentrySDK.start { options in
            options.dsn = "https://f60b8f8292657cf63af9e236cbde7b42@o225140.ingest.us.sentry.io/4511252871118848"

            // Adds IP for users.
            // For more information, visit: https://docs.sentry.io/platforms/apple/data-management/data-collected/
            options.sendDefaultPii = true

            // Set tracesSampleRate to 1.0 to capture 100% of transactions for performance monitoring.
            // We recommend adjusting this value in production.
            options.tracesSampleRate = 1.0

            // Configure profiling. Visit https://docs.sentry.io/platforms/apple/profiling/ to learn more.
            options.configureProfiling = {
                $0.sessionSampleRate = 1.0 // We recommend adjusting this value in production.
                $0.lifecycle = .trace
            }

            // Uncomment the following lines to add more data to your events
            // options.attachScreenshot = true // This adds a screenshot to the error events
            // options.attachViewHierarchy = true // This adds the view hierarchy to the error events
            
            // Enable experimental logging features
            options.experimental.enableLogs = true
        }
        // Remove the next line after confirming that your Sentry integration is working.
        SentrySDK.capture(message: "This app uses Sentry! :)")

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
