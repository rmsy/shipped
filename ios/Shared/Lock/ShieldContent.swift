// ShieldContent.swift
import Foundation

/// What a shield says, for the `ShieldConfig` extension to draw (#100). The
/// same shield covers picked apps, categories and websites.
///
/// Pure: the settings, today's record and the last lock decision come in,
/// with the time and zone. Today is judged by its commits, as the lock
/// judges it, so the shield never disagrees with the decision its button
/// runs.
public struct ShieldContent: Equatable, Sendable {
    public enum Message: Equatable, Sendable {
        /// Today's goal isn't met: how many commits are left, of today's
        /// count and the goal.
        case commitsLeft(left: Int, counted: Int, goal: Int)
        /// No linked account works: the lock's reason is `reconnect`.
        case reconnect
        /// Today's goal is met and the shield is still up: a process that
        /// can't lift it counted the last commit, as the notification
        /// extension does. The button lifts it.
        case goalMet(counted: Int, goal: Int)
        /// The store couldn't be read: there is nothing to say but the
        /// app's name. The button decides, as on every shield.
        case unreadable
    }

    /// What the one button says. What it does is `ShieldButton`'s, decided
    /// when it is pressed.
    public enum Button: Equatable, Sendable {
        case close
        /// Opens Shipped, which shows its Reconnect GitHub screen.
        case reconnect
        case `continue`
    }

    public var message: Message
    public var button: Button

    public init(message: Message, button: Button) {
        self.message = message
        self.button = button
    }

    /// The shield at `now`.
    ///
    /// - Parameters:
    ///   - today: Today's record, if anything was counted yet. One for
    ///     another day says nothing about today.
    ///   - lastLock: The last lock decision (`DeviceMarkers.lastLock`).
    ///   - canOpenShipped: Whether the button can open Shipped
    ///     (`ShieldButton.canOpenShipped`). Where it can't, the reconnect
    ///     shield's button says Close: it never promises what it can't do.
    public static func make(settings: UserSettings, today: DayRecord?, lastLock: LockOutcome?, at now: Date,
                            timeZone: TimeZone, canOpenShipped: Bool) throws -> ShieldContent {
        let day = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day
        // As `LockDecision` reads it: today is still open even if its
        // record was closed.
        var record = today.flatMap { $0.day == day ? $0 : nil } ?? DayRecord(day: day)
        record.close = nil
        let counted = try DayProgress.counted(record, settings: settings, timeZone: timeZone)
        let goal = settings.goal.value
        if counted >= goal {
            return ShieldContent(message: .goalMet(counted: counted, goal: goal), button: .continue)
        }
        if lastLock?.reason == .reconnect {
            return ShieldContent(message: .reconnect, button: canOpenShipped ? .reconnect : .close)
        }
        return ShieldContent(message: .commitsLeft(left: goal - counted, counted: counted, goal: goal),
                             button: .close)
    }

    /// The shield now, from the store. A store that can't be read gives
    /// `unreadable` rather than no shield.
    public static func read(from store: () throws -> SharedStore = { try SharedStore.open() }, at now: Date = Date(),
                            timeZone: TimeZone = .current,
                            canOpenShipped: Bool = ShieldButton.canOpenShipped) -> ShieldContent {
        do {
            let store = try store()
            let settings: UserSettings = try store.read(.settings)
            let day = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day
            let today: DayRecord = try store.read(.day(day))
            let markers: DeviceMarkers = try store.read(.deviceMarkers)
            return try make(settings: settings, today: today, lastLock: markers.lastLock, at: now,
                            timeZone: timeZone, canOpenShipped: canOpenShipped)
        } catch {
            return ShieldContent(message: .unreadable, button: .close)
        }
    }
}

// MARK: - Words

/// All of it is a placeholder until Isaac approves it (#129). The strings
/// are in `ShieldContent.xcstrings`, in SharedKit's own bundle.
extension ShieldContent {
    private static let table = "ShieldContent"

    public var title: String {
        switch message {
        case .commitsLeft(let left, _, _):
            return String(localized: "\(left) more commits", table: Self.table, bundle: .sharedKit,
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
        switch message {
        case .commitsLeft(_, let counted, let goal):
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
        switch button {
        case .close:
            return String(localized: "Close", table: Self.table, bundle: .sharedKit,
                          comment: "Shield, button: closes the locked app.")
        case .reconnect:
            return Self.reconnectGitHub
        case .continue:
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

    /// Whether a shield's button can open Shipped. Apple's response for it
    /// (`ShieldActionResponse.openParentalControlsApp`) is in iOS 26.5 and
    /// later, and named only by SDKs from that version on. Those come with
    /// a Swift 6.4 compiler or later, so a build with an older Xcode
    /// answers `false` on every iOS, and its reconnect shield says Close.
    public static var canOpenShipped: Bool {
        #if compiler(>=6.4)
        if #available(iOS 26.5, *) { return true }
        #endif
        return false
    }

    /// How long a press waits for the Worker's log before it decides on
    /// what the device has: the shield shows nothing while it waits.
    static let catchUpDeadline: Duration = .seconds(3)

    /// A press, in the `ShieldAction` extension. It asks the Worker's log
    /// with the App Check token the app last saved (`AppCheckTokenShare`),
    /// and nothing when there is none with time left. It makes that one
    /// request: the device's state is told to the Worker by the app's next
    /// arrival.
    public static func press() async -> Press {
        let client = AppCheckTokenShare.shared.workerClient()
        return await press(canOpenShipped: canOpenShipped, deadline: catchUpDeadline, catchUp: {
            guard let client else { return .notAsked }
            return try await CatchUp.run(force: false, store: Ingest.openStore(), keys: Ingest.linkKeys, now: Date(),
                                         timeZone: .current, log: client.log)
        }, decide: { try LockEnforcer.run(.shieldButton) })
    }

    /// Catches up for at most `deadline`, then decides. A catch-up that
    /// couldn't run, found nothing or ran out of time changes nothing: the
    /// decision is made on what the device has, so offline the button
    /// answers as "not met" at once. A decision that failed took the shield
    /// down (`LockEnforcer.run`), so the app opens.
    static func press(canOpenShipped: Bool, deadline: Duration,
                      catchUp: @escaping @Sendable () async throws -> CatchUp.Outcome,
                      decide: () throws -> LockOutcome) async -> Press {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { _ = try? await catchUp() }
            group.addTask { try? await Task.sleep(for: deadline) }
            // Whichever ends first: the other is cancelled, and a cancelled
            // request reads as no answer.
            await group.next()
            group.cancelAll()
        }
        guard let outcome = try? decide(), outcome.isLocked else { return .appOpens }
        return outcome.reason == .reconnect && canOpenShipped ? .openShipped : .closeApp
    }
}
