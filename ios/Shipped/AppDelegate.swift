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

/// Starts Sentry only in the app on a real device, outside tests. CI
/// runs only on simulators, so nothing it runs can reach Sentry.
private func startSentry() {
    #if targetEnvironment(simulator)
    return
    #else
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
    SentrySDK.start { options in
        options.dsn = "https://f60b8f8292657cf63af9e236cbde7b42@o225140.ingest.us.sentry.io/4511252871118848"
        // sendDefaultPii stays at its default (false): crash and error
        // reports don't need IP addresses or request data. Environment
        // defaults to "production".
        #if DEBUG
        options.environment = "development"
        options.tracesSampleRate = 1.0
        #else
        options.tracesSampleRate = 0.1
        #endif
    }
    #endif
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    let appState = AppState(authorizer: appCheckAuthorizer)
    private lazy var backend = BackendClient(authorizer: appCheckAuthorizer)
    private var storeProblemsObserver: NSObjectProtocol?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Order matters: setAppCheckProviderFactory MUST run before
        // FirebaseApp.configure(), otherwise the default (no) provider is
        // installed and App Check tokens won't mint.
        AppCheck.setAppCheckProviderFactory(ShippedAppCheckProviderFactory())
        FirebaseApp.configure()

        startSentry()

        reportStoreProblems()

        // Nothing decides the lock until #98 fills `LockEnforcer`, so lift
        // any shield a 0.1 build left: otherwise those apps stay blocked.
        // #98 replaces this line with its own entry-point call.
        ShieldController().clear()

        // Background-only push; no user alert prompt required.
        application.registerForRemoteNotifications()
        BackgroundRefresh.register()
        DeviceActivityScheduler.rescheduleDailyInterval(
            minutesAfterLocalMidnight: appState.dayEndMinutes
        )
        return true
    }

    /// Sends Sentry what the shared store found wrong, in this process or in
    /// an extension, which can't run Sentry: now, and whenever more is found.
    private func reportStoreProblems() {
        // Opening is retried wherever the store is used next; this reports
        // the first failure.
        let store: SharedStore
        do {
            store = try SharedStore.open()
        } catch {
            SentrySDK.capture(error: error)
            return
        }
        let report: @Sendable () -> Void = {
            for problem in (try? store.takeProblems()) ?? [] {
                SentrySDK.capture(message: "SharedStore: \(problem)") { $0.setLevel(.error) }
            }
        }
        storeProblemsObserver = NotificationCenter.default.addObserver(
            forName: SharedStore.didChange, object: store, queue: nil
        ) { notification in
            if SharedStore.Change(notification)?.mayIncludeProblems == true {
                DispatchQueue.global(qos: .utility).async(execute: report)
            }
        }
        DispatchQueue.global(qos: .utility).async(execute: report)
    }

    // MARK: - APNs registration

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        try? SharedStore.open().update(.deviceSetup) { $0.pushToken = token }
        Task { @MainActor in
            await Registrar.registerCurrentDevice(
                apnsToken: token,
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
        let result = (try? PushApplier.apply(userInfo: userInfo)) ?? .noData
        Task { @MainActor in
            appState.refreshFromStorage()
            completionHandler(result == .newData ? .newData : .noData)
        }
    }
}
