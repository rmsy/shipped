// SettingsLockCheck.swift
import Foundation
import SharedKit

/// What a settings change does to the lock right now, so a page can say
/// before saving that it locks the apps again. Pure: it runs the lock's own
/// decision (`LockDecision`) on the settings before and after.
///
/// It reads the picks as the model holds them, without decoding them: picks
/// that are there count as picks. The decision the store runs on saving
/// (`LockEnforcer`) is the one that acts.
enum SettingsLockCheck {
    /// Whether saving `new` in place of `current` locks apps that are open
    /// now: the goal raised past today's count, today turned back on, or a
    /// day end that moves "now" into a day whose goal isn't met.
    static func locksAgain(from current: UserSettings, to new: UserSettings, snapshot: AppSnapshot,
                           now: Date, timeZone: TimeZone) -> Bool {
        var before = snapshot
        before.settings = current
        var after = snapshot
        after.settings = new
        return locksAgain(before: before, after: after, now: now, timeZone: timeZone)
    }

    /// Whether saving `picks` as this device's picked apps locks apps that
    /// are open now: picks that couldn't be read before (as on a restored
    /// phone) left everything open, and new ones can be read.
    static func locksAgain(picks: Data, snapshot: AppSnapshot, now: Date, timeZone: TimeZone) -> Bool {
        var after = snapshot
        after.device?.appSelection = picks
        if after.deviceMarkers.lastLock?.reason == .appsUnreadable { after.deviceMarkers.lastLock = nil }
        return locksAgain(before: snapshot, after: after, now: now, timeZone: timeZone)
    }

    /// Whether `after` locks apps that `before` leaves open, at `now`.
    private static func locksAgain(before: AppSnapshot, after: AppSnapshot, now: Date, timeZone: TimeZone) -> Bool {
        guard let was = outcome(before.settings, snapshot: before, now: now, timeZone: timeZone),
              let will = outcome(after.settings, snapshot: after, now: now, timeZone: timeZone) else { return false }
        return !was.isLocked && will.isLocked
    }

    /// The lock decision for `settings` at `now`, or `nil` if it can't be
    /// worked out (no device yet, or a day out of range).
    static func outcome(_ settings: UserSettings, snapshot: AppSnapshot, now: Date,
                        timeZone: TimeZone) -> LockOutcome? {
        guard let device = snapshot.device,
              let today = self.today(settings, now: now, timeZone: timeZone) else { return nil }
        let input = LockInput(
            now: now, timeZone: timeZone, device: device,
            appsReadable: snapshot.deviceMarkers.lastLock?.reason != .appsUnreadable,
            settings: settings,
            today: snapshot.days.last { $0.day == today.day },
            subscription: snapshot.subscription,
            passUses: snapshot.passUses
        )
        return try? LockDecision.decide(input, setupFinished: snapshot.setupFinished)
    }

    /// The day `now` belongs to under `settings`' day end, as the counting
    /// code decides it (`DayBoundary`).
    static func today(_ settings: UserSettings, now: Date, timeZone: TimeZone) -> DayInterval? {
        try? DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone)
    }
}
