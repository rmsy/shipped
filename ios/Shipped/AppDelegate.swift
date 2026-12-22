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
        req.setValue(token.token, forHTTPHeaderField: AppCheckTokenShare.header)
        // Lent to the shield's button, which can't mint one (#553).
        AppCheckTokenShare.shared.save(token.token, expiresAt: token.expirationDate)
    }
}

/// Starts Sentry only in the app on a real device, outside tests. CI
/// runs only on simulators, so nothing it runs can reach Sentry.
private func startSentry() {
    #if targetEnvironment(simulator)
    return
    #else
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
    SentrySDK.start(options: sentryOptions())
    #endif
}

/// Sentry's options, kept apart from `startSentry()` so tests can check
/// them on a simulator.
func sentryOptions() -> Options {
    let options = Options()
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
    // No request URL reaches Sentry (#390): our paths carry push tokens,
    // GitHub user IDs and repo names. Turned off rather than scrubbed, so a
    // new path can't leak by missing a scrub rule.
    options.enableNetworkBreadcrumbs = false
    options.enableNetworkTracking = false
    options.enableCaptureFailedRequests = false
    return options
}

/// Reports an error to Sentry. Never call `SentrySDK.capture(error:)`
/// itself, which sends everything the error holds.
func captureError(_ error: Error, while action: StaticString) {
    SentrySDK.capture(error: sentryError(error, while: action))
}

/// What Sentry gets of an error (#414): its domain and code (for a Swift
/// enum, its type and the number of its case), the same of the errors under
/// it, and what we were doing, fixed in the source. Built from what may go
/// rather than scrubbed of what may not, so a failing URL, a file path or a
/// coding path that names a repo can't get through in a new kind of error.
func sentryError(_ error: Error, while action: StaticString? = nil) -> NSError {
    let error = error as NSError
    var userInfo: [String: Any] = [:]
    // Sentry shows the debug description as the error's title.
    userInfo[NSDebugDescriptionErrorKey] = action?.description
    if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
        userInfo[NSUnderlyingErrorKey] = sentryError(underlying)
    }
    return NSError(domain: error.domain, code: error.code, userInfo: userInfo)
}

/// What Sentry gets of a store problem: what happened to which file. Not
/// why it couldn't be read, which quotes the file, repo names included.
func sentryMessage(_ problem: StoreProblem) -> String {
    switch problem.kind {
    case .newerFormat: "SharedStore: \(problem.file) is from a newer version (format \(problem.format ?? 0))"
    case .corrupt: "SharedStore: \(problem.file) was unreadable and set aside"
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    let appState = AppState()
    private var storeProblemsObserver: NSObjectProtocol?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Order matters: setAppCheckProviderFactory MUST run before
        // FirebaseApp.configure(), otherwise the default (no) provider is
        // installed and App Check tokens won't mint.
        AppCheck.setAppCheckProviderFactory(ShippedAppCheckProviderFactory())
        FirebaseApp.configure()

        startSentry()

        // Before anything that catches up from the Worker's log.
        let worker = WorkerClient(baseURL: BackendEnvironment.current.workerURL, authorizer: appCheckAuthorizer)
        Ingest.client = worker
        // Registers this device for its accounts' commits, and keeps their
        // tokens fresh. Not in tests or on fixture data, which have no
        // accounts of their own.
        if LaunchOptions.current == .normal, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            PushRegistration.shared.start(client: worker)
        }

        reportStoreProblems()
        CloudSync.shared.start()

        // RevenueCat, once, and the subscription state into the store. A
        // launch on fixtures sells fixed plans and writes nothing.
        if LaunchOptions.current == .normal { Subscriptions.shared.start() }

        // Decides the lock, which also registers the day-end schedule.
        _ = try? LockEnforcer.run(.appOpen)

        // Background-only push; no user alert prompt required.
        application.registerForRemoteNotifications()
        BackgroundRefresh.register()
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
            captureError(error, while: "opening the shared store")
            return
        }
        let report: @Sendable () -> Void = {
            for problem in (try? store.takeProblems()) ?? [] {
                SentrySDK.capture(message: sentryMessage(problem)) { $0.setLevel(.error) }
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
        PushRegistration.shared.pushTokenReceived(deviceToken.map { String(format: "%02x", $0) }.joined())
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        #if DEBUG
        print("APNs registration failed: \(error)")
        #endif
    }

    // MARK: - Silent push

    /// iOS allows about 30 seconds for a silent push. Whatever is still
    /// running after this long is cancelled, and the push is reported by
    /// what it brought itself.
    private static let pushTimeLimit: Duration = .seconds(25)

    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        // Applied before anything is awaited; a store that can't be written
        // leaves it to the catch-up.
        let applied = (try? PushApplier.apply(userInfo: userInfo))
            ?? PushApplier.Applied(changed: false, needsCatchUp: true)
        let completion = PushCompletion { [appState] result in
            appState.refreshFromStorage()
            completionHandler(result)
        }
        let work = Task { await PushApplier.complete(applied) }
        let timer = Task { @MainActor in
            try? await Task.sleep(for: Self.pushTimeLimit)
            guard !Task.isCancelled else { return }
            work.cancel()
            completion.finish(applied.changed ? .newData : .noData)
        }
        Task { @MainActor in
            let result = await work.value
            timer.cancel()
            completion.finish(result == .newData ? .newData : .noData)
        }
    }
}

/// Calls a push's completion handler once: when its work ends, or when its
/// time is up, whichever comes first.
@MainActor
private final class PushCompletion {
    private var handler: ((UIBackgroundFetchResult) -> Void)?

    init(_ handler: @escaping (UIBackgroundFetchResult) -> Void) {
        self.handler = handler
    }

    func finish(_ result: UIBackgroundFetchResult) {
        guard let handler else { return }
        self.handler = nil
        handler(result)
    }
}
