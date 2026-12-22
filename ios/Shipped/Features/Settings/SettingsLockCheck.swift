// SettingsLockCheck.swift
import Foundation
import SharedKit

/// What a settings change does to the lock right now, so a page can say
/// before saving that it locks the apps again. Pure: it asks what the
/// store's run would decide (`LockFacts`) before and after the change.
enum SettingsLockCheck {
    /// Whether saving `new` as the settings locks apps that are open now:
    /// the goal raised past today's count, today turned back on, or a day
    /// end that moves "now" into a day whose goal isn't met.
    static func locksAgain(to new: UserSettings, snapshot: AppSnapshot, now: Date, timeZone: TimeZone) -> Bool {
        locksAgain(from: outcome(snapshot.settings, snapshot: snapshot, now: now, timeZone: timeZone),
                   to: outcome(new, snapshot: snapshot, now: now, timeZone: timeZone))
    }

    /// Whether saving `picks` as this device's picked apps locks apps that
    /// are open now: the saved ones are empty or can't be read (as on a
    /// restored phone), which left everything open, and the new ones can.
    static func locksAgain(picks: Data, snapshot: AppSnapshot, now: Date, timeZone: TimeZone) -> Bool {
        var after = snapshot
        after.device?.appSelection = picks
        return locksAgain(from: outcome(snapshot.settings, snapshot: snapshot, now: now, timeZone: timeZone),
                          to: outcome(after.settings, snapshot: after, now: now, timeZone: timeZone))
    }

    private static func locksAgain(from was: LockOutcome?, to will: LockOutcome?) -> Bool {
        guard let was, let will else { return false }
        return !was.isLocked && will.isLocked
    }

    /// What the lock would decide at `now` with `settings` in place of the
    /// snapshot's, or `nil` if it can't be worked out (no device yet, or a
    /// day out of range).
    static func outcome(_ settings: UserSettings, snapshot: AppSnapshot, now: Date,
                        timeZone: TimeZone) -> LockOutcome? {
        guard let device = snapshot.device else { return nil }
        let facts = LockFacts(settings: settings, subscription: snapshot.subscription, device: device,
                              passUses: snapshot.passUses, setupFinished: snapshot.setupFinished,
                              readPicks: LockPicks.read)
        return try? facts.outcome(days: snapshot.days, filedBy: snapshot.settings.dayEnd.value, now: now,
                                  timeZone: timeZone)
    }
}
