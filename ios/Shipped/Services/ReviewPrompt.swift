// ReviewPrompt.swift
import StoreKit
import UIKit
import SharedKit

/// When Shipped asks for an App Store rating (#68): only with Apple's own
/// prompt, only once the user has seen Shipped work, and rarely.
///
/// It asks a moment after the user closes the recap, from their third met
/// day on, and never:
/// - on the day this device was set up;
/// - on a day the emergency pass was used;
/// - within 14 days of the last ask on any device: the last ask is a
///   synced marker, so two devices don't both ask;
/// - twice for one app version on this device.
///
/// iOS has the last word: it shows the prompt at most three times a year,
/// and never once the user has turned off in-app ratings. Nothing about it
/// goes to the server.
enum ReviewPrompt {
    /// The met days it takes before Shipped asks.
    static let metDaysNeeded = 3
    /// The least time between two asks.
    static let minimumGap: TimeInterval = 14 * 24 * 60 * 60
    /// How long after the recap closes it asks, so the prompt doesn't come
    /// up while the recap is still leaving.
    static let delayAfterClose: Duration = .milliseconds(600)

    /// Whether it is time to ask. Pure.
    ///
    /// - Parameters:
    ///   - metDays: Days the goal was met so far, today included.
    ///   - lastAskedAt: The last ask on any device (`SyncedMarkers`).
    ///   - passUsedToday: Whether the emergency pass ran during today.
    ///   - setUpToday: Whether this device was set up today.
    ///   - lastAskedVersion: The app version this device last asked on.
    ///   - version: The app version running.
    ///   - now: The time now.
    static func isDue(metDays: Int, lastAskedAt: Date?, passUsedToday: Bool, setUpToday: Bool,
                      lastAskedVersion: String?, version: String, now: Date) -> Bool {
        guard metDays >= metDaysNeeded, !passUsedToday, !setUpToday, lastAskedVersion != version else {
            return false
        }
        guard let lastAskedAt else { return true }
        // A last ask in the future (another device's clock) waits too.
        return now.timeIntervalSince(lastAskedAt) >= minimumGap
    }

    /// The days the goal was met, today included when `todayMet`. A past
    /// day answers from its close, or, before it has one, from whether its
    /// goal was met.
    static func metDays(_ days: [DayRecord], today: DayKey, todayMet: Bool) -> Int {
        let past = days.filter { $0.day < today && ($0.close?.met ?? ($0.goalMetAt != nil)) }
        return past.count + (todayMet ? 1 : 0)
    }

    /// Whether any pass ran during `day`, even partly: one started just
    /// before the day end and running past it counts for both days.
    static func passUsed(_ uses: [PassUse], during day: DayInterval) -> Bool {
        uses.contains { $0.startedAt < day.end && $0.endsAt > day.start }
    }

    /// The version people see on the App Store, as "1.2".
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

/// What this device keeps about asking, in its own defaults: the app
/// version it last asked on, and when it first thought about asking, which
/// stands in for the day it was set up (no setup date is stored anywhere
/// else). The first recap closed on a device is therefore never asked
/// after, even on a device set up long before.
struct ReviewPromptLog {
    private static let askedVersionKey = "reviewPrompt.askedVersion"
    private static let firstConsideredKey = "reviewPrompt.firstConsideredAt"

    var defaults: UserDefaults = .standard

    var askedVersion: String? { defaults.string(forKey: Self.askedVersionKey) }

    /// The first time this device thought about asking; `now` the first
    /// time, which is kept.
    func firstConsidered(now: Date) -> Date {
        if let first = defaults.object(forKey: Self.firstConsideredKey) as? Date { return first }
        defaults.set(now, forKey: Self.firstConsideredKey)
        return now
    }

    func recordAsk(version: String) {
        defaults.set(version, forKey: Self.askedVersionKey)
    }
}

extension AppModel {
    /// Asks for an App Store rating a moment after the recap closes, if
    /// `ReviewPrompt` says it is due then and Shipped is still in the
    /// foreground, with Apple's prompt in the active window scene. The ask
    /// is recorded first, on every device, and counts whether or not iOS
    /// shows the prompt (it doesn't say); if that write fails it doesn't
    /// ask. Never on a fixture (previews, tests, the scene launcher), where
    /// the system prompt would cover the screen.
    func askForReviewIfDue(log: ReviewPromptLog = ReviewPromptLog()) {
        guard source is StoreSource else { return }
        Task { @MainActor in
            try? await Task.sleep(for: ReviewPrompt.delayAfterClose)
            let active = UIApplication.shared.connectedScenes
                .first { $0.activationState == .foregroundActive } as? UIWindowScene
            guard let active, reviewIsDue(log: log) else { return }
            var markers = syncedMarkers
            markers.lastReviewPromptAt = source.now
            guard (try? save(.syncedMarkers(markers))) != nil else { return }
            log.recordAsk(version: ReviewPrompt.appVersion)
            AppStore.requestReview(in: active)
        }
    }

    /// Whether `ReviewPrompt` says to ask now, from the model and `log`.
    /// The first time it runs on a device it notes that time in `log`.
    func reviewIsDue(log: ReviewPromptLog, version: String = ReviewPrompt.appVersion) -> Bool {
        guard let today, let todayInterval else { return false }
        let now = source.now
        return ReviewPrompt.isDue(
            metDays: ReviewPrompt.metDays(days, today: today.day,
                                          todayMet: isGoalMet == true || today.goalMetAt != nil),
            lastAskedAt: syncedMarkers.lastReviewPromptAt,
            passUsedToday: ReviewPrompt.passUsed(passUses, during: todayInterval),
            setUpToday: log.firstConsidered(now: now) >= todayInterval.start,
            lastAskedVersion: log.askedVersion,
            version: version,
            now: now
        )
    }
}
