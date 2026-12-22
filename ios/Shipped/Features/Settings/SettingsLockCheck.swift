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
        guard var facts = LockFacts(snapshot),
              isOpen(facts, snapshot: snapshot, now: now, timeZone: timeZone) else { return false }
        facts.settings = new
        return outcome(facts, snapshot: snapshot, now: now, timeZone: timeZone)?.isLocked == true
    }

    /// Whether saving `picks` as this device's picked apps locks apps that
    /// are open now: the saved ones are empty or can't be read (as on a
    /// restored phone), which left everything open, and the new ones can.
    static func locksAgain(picks: Data, snapshot: AppSnapshot, now: Date, timeZone: TimeZone) -> Bool {
        guard let facts = LockFacts(snapshot),
              isOpen(facts, snapshot: snapshot, now: now, timeZone: timeZone) else { return false }
        var after = snapshot
        after.device?.appSelection = picks
        return outcome(after.settings, snapshot: after, now: now, timeZone: timeZone)?.isLocked == true
    }

    /// What the lock would decide at `now` with `settings` in place of the
    /// snapshot's, or `nil` if it can't be worked out (no device yet, or a
    /// day out of range).
    static func outcome(_ settings: UserSettings, snapshot: AppSnapshot, now: Date,
                        timeZone: TimeZone) -> LockOutcome? {
        guard var facts = LockFacts(snapshot) else { return nil }
        facts.settings = settings
        return outcome(facts, snapshot: snapshot, now: now, timeZone: timeZone)
    }

    /// The snapshot's days are filed by its own day end, whatever `facts`
    /// change it to.
    private static func outcome(_ facts: LockFacts, snapshot: AppSnapshot, now: Date,
                                timeZone: TimeZone) -> LockOutcome? {
        try? facts.outcome(days: snapshot.days, filedBy: snapshot.settings.dayEnd.value, now: now,
                           timeZone: timeZone)
    }

    private static func isOpen(_ facts: LockFacts, snapshot: AppSnapshot, now: Date, timeZone: TimeZone) -> Bool {
        outcome(facts, snapshot: snapshot, now: now, timeZone: timeZone)?.isLocked == false
    }
}

private extension LockFacts {
    /// What the store holds, as the model last read it; `nil` before the
    /// device's setup is made on first launch.
    init?(_ snapshot: AppSnapshot) {
        guard let device = snapshot.device else { return nil }
        self.init(settings: snapshot.settings, subscription: snapshot.subscription, device: device,
                  passUses: snapshot.passUses, setupFinished: snapshot.setupFinished, readPicks: LockPicks.read)
    }
}
