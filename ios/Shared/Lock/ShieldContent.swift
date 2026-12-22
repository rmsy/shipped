// ShieldContent.swift
import Foundation
#if canImport(ManagedSettings)
import ManagedSettings
#endif

/// What a shield says, for the `ShieldConfig` extension to draw (#100). The
/// same shield covers picked apps, categories and websites.
public enum ShieldContent: Equatable, Sendable {
    /// Today's goal isn't met: today's count, of the goal.
    case commitsLeft(counted: Int, goal: Int)
    /// No linked account works: the lock's reason is `reconnect`. Where the
    /// button can't open Shipped (`ShieldButton.canOpenShipped`) it says
    /// Close: it never promises what it can't do.
    case reconnect(opensShipped: Bool)
    /// Today's goal is met and the shield is still up: a process that
    /// can't lift it counted the last commit, as the notification
    /// extension does. The button lifts it.
    case goalMet(counted: Int, goal: Int)
    /// The store couldn't be read: there is nothing to say but the app's
    /// name. The button decides, as on every shield.
    case unreadable

    /// The shield for today's count, the goal and the last lock decision
    /// (`DeviceMarkers.lastLock`).
    static func make(counted: Int, goal: Int, lastLock: LockOutcome?, canOpenShipped: Bool) -> ShieldContent {
        if counted >= goal { return .goalMet(counted: counted, goal: goal) }
        if lastLock?.reason == .reconnect { return .reconnect(opensShipped: canOpenShipped) }
        return .commitsLeft(counted: counted, goal: goal)
    }

    /// The shield now, from the store. Today is judged by its commits, as
    /// the lock judges it, so the shield never disagrees with the decision
    /// its button runs. A store that can't be read gives `unreadable`
    /// rather than no shield.
    public static func read(from store: () throws -> SharedStore = { try SharedStore.open() }, at now: Date = Date(),
                            timeZone: TimeZone = .current,
                            canOpenShipped: Bool = ShieldButton.canOpenShipped) -> ShieldContent {
        do {
            let store = try store()
            let settings: UserSettings = try store.read(.settings)
            let day = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day
            // As `LockDecision` reads it: today is still open even if its
            // record was closed.
            var today: DayRecord = try store.read(.day(day))
            today.close = nil
            let markers: DeviceMarkers = try store.read(.deviceMarkers)
            return make(counted: try DayProgress.counted(today, settings: settings, timeZone: timeZone),
                        goal: settings.goal.value, lastLock: markers.lastLock, canOpenShipped: canOpenShipped)
        } catch {
            return .unreadable
        }
    }
}

// MARK: - Words

/// All of it is a placeholder until Isaac approves it (#129). The strings
/// are in `ShieldContent.xcstrings`, in SharedKit's own bundle.
extension ShieldContent {
    private static let table = "ShieldContent"

    public var title: String {
        switch self {
        case .commitsLeft(let counted, let goal):
            return String(localized: "\(goal - counted) more commits", table: Self.table, bundle: .sharedKit,
                          comment: "Shield, title: commits left before today's goal is met, as '2 more commits'.")
        case .reconnect:
            return Self.reconnectGitHub
        case .goalMet:
            return String(localized: "Goal met", table: Self.table, bundle: .sharedKit,
                          comment: "Shield, title: today's goal is met and the shield is about to lift.")
        case .unreadable:
            // The app's name, which isn't translated.
            return "Shipped"
        }
    }

    public var subtitle: String? {
        switch self {
        case .commitsLeft(let counted, let goal):
            return String(localized: "\(counted) of \(goal) shipped today. Hit \(goal) to unlock.",
                          table: Self.table, bundle: .sharedKit,
                          comment: "Shield, under the title: today's commits of the goal, then the goal again, as '3 of 5 shipped today. Hit 5 to unlock.'")
        case .reconnect:
            return String(localized: "Shipped can’t see your commits. Open Shipped to reconnect GitHub.",
                          table: Self.table, bundle: .sharedKit,
                          comment: "Shield, under 'Reconnect GitHub': no linked GitHub account works.")
        case .goalMet(let counted, let goal):
            return String(localized: "\(counted) of \(goal) shipped today.", table: Self.table, bundle: .sharedKit,
                          comment: "Shield, under 'Goal met': today's commits of the goal, as '5 of 5 shipped today.'")
        case .unreadable:
            return nil
        }
    }

    public var buttonLabel: String {
        switch self {
        case .commitsLeft, .reconnect(opensShipped: false), .unreadable:
            return String(localized: "Close", table: Self.table, bundle: .sharedKit,
                          comment: "Shield, button: closes the locked app.")
        case .reconnect(opensShipped: true):
            return Self.reconnectGitHub
        case .goalMet:
            return String(localized: "Continue", table: Self.table, bundle: .sharedKit,
                          comment: "Shield, button under 'Goal met': lifts the shield and opens the app.")
        }
    }

    private static var reconnectGitHub: String {
        String(localized: "Reconnect GitHub", table: table, bundle: .sharedKit,
               comment: "Shield: the title when no linked GitHub account works, and the button that opens Shipped to fix it.")
    }
}

private final class SharedKitBundleToken {}

private extension Bundle {
    /// SharedKit's own bundle, which holds its String Catalogs: an
    /// extension's main bundle is the extension's.
    static let sharedKit = Bundle(for: SharedKitBundleToken.self)
}

// MARK: - The button

/// The shield's one button (#100): quietly catch up, decide the lock
/// afresh, and answer by the decision. It never says it checked.
public enum ShieldButton {
    /// What the system is told to do after a press.
    public enum Press: Equatable, Sendable {
        /// The shield came down: nothing more to do, the app is there.
        case appOpens
        /// Still locked: close the app.
        case closeApp
        /// Still locked, and only Shipped can fix it: open Shipped.
        case openShipped
    }

    #if canImport(ManagedSettings)
    /// Apple's response that opens Shipped from a shield
    /// (`ShieldActionResponse.openParentalControlsApp`), or `nil` where
    /// there is none. It is in iOS 26.5 and later, and named only by SDKs
    /// from that version on. Xcode 27, with the Swift 6.4 compiler, is the
    /// first known here to have one, so a build with an older Xcode has
    /// none on any iOS.
    public static var openShippedResponse: ShieldActionResponse? {
        #if compiler(>=6.4)
        if #available(iOS 26.5, *) { return .openParentalControlsApp }
        #endif
        return nil
    }
    #endif

    /// Whether a shield's button can open Shipped. The reconnect shield's
    /// button says so only where this is true.
    public static var canOpenShipped: Bool {
        #if canImport(ManagedSettings)
        return openShippedResponse != nil
        #else
        return false
        #endif
    }

    /// How long a press waits for the Worker's log before it decides on
    /// what the device has: the shield shows nothing while it waits.
    static let catchUpDeadline: TimeInterval = 3

    /// A press, in the `ShieldAction` extension. It asks the Worker's log
    /// with the App Check token the app last saved (`AppCheckTokenShare`),
    /// and nothing when there is none with time left. It makes that one
    /// request: the device's state is told to the Worker by the app's next
    /// arrival.
    public static func press() async -> Press {
        let client = AppCheckTokenShare.shared.workerClient()
        return await press(canOpenShipped: canOpenShipped, deadline: catchUpDeadline, catchUp: {
            guard let client else { return .notAsked }
            return try await catchUp(store: Ingest.openStore(), keys: Ingest.linkKeys, now: Date(),
                                     timeZone: .current, log: client.log)
        }, decide: { try LockEnforcer.run(.shieldButton) })
    }

    /// A press's catch-up. Every press asks, whenever the last catch-up
    /// was: under the once-a-minute limit, a press just after one that came
    /// before the commit reached the log would ask nothing.
    static func catchUp(store: SharedStore, keys: () throws -> [GitHubUserID: LinkKey], now: Date,
                        timeZone: TimeZone,
                        log: (Date?, [LinkKey]) async throws -> LogResponse) async throws -> CatchUp.Outcome {
        try await CatchUp.run(force: true, store: store, keys: keys, now: now, timeZone: timeZone, log: log)
    }

    /// Catches up for at most `deadline`, then decides. A catch-up that
    /// couldn't run, found nothing or ran out of time changes nothing: the
    /// decision is made on what the device has, so offline the button
    /// answers as "not met" at once. A decision that failed took the shield
    /// down (`LockEnforcer.run`), so the app opens.
    static func press(canOpenShipped: Bool, deadline: TimeInterval,
                      catchUp: @escaping @Sendable () async throws -> CatchUp.Outcome,
                      decide: () throws -> LockOutcome) async -> Press {
        // A request cut off at the deadline reads as no answer.
        _ = await Baseline.within(deadline, catchUp)
        guard let outcome = try? decide(), outcome.isLocked else { return .appOpens }
        return outcome.reason == .reconnect && canOpenShipped ? .openShipped : .closeApp
    }
}
