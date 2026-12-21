// LockDecision.swift
import Foundation

/// Should the apps be locked right now? One pure function, run from scratch
/// at every entry point: the clock, the time zone and everything it reads
/// come in through `LockInput`.
///
/// In order, the first that applies wins:
/// 1. not set up on this device (onboarding not finished here, no picks, or
///    no linked account the GitHub App is installed for), Screen Time
///    access off, or picked apps
///    unreadable: unlocked;
/// 2. subscription ended, after Apple's grace period: unlocked;
/// 3. today is a day off: unlocked until the day ends;
/// 4. an emergency pass is running, by the pass's own rule
///    (`PassRules.running`): unlocked until it ends;
/// 5. today's goal is met: unlocked until the day ends;
/// 6. otherwise locked, with the reason "reconnect" when every linked
///    account needs reconnecting.
public enum LockDecision {
    /// - Parameter setupFinished: Whether onboarding finished on this
    ///   device. Until it has, nothing locks.
    public static func decide(_ input: LockInput, setupFinished: Bool) throws -> LockOutcome {
        let settings = input.settings
        let today = try DayBoundary.day(containing: input.now, dayEnd: settings.dayEnd.value,
                                        timeZone: input.timeZone)

        if let reason = setupProblem(device: input.device, appsReadable: input.appsReadable, settings: settings,
                                     setupFinished: setupFinished) {
            return LockOutcome(reason: reason)
        }
        if SubscriptionLapse.hasEnded(input.subscription, at: input.now) {
            return LockOutcome(reason: .subscriptionEnded)
        }
        if !DayProgress.isCountingDay(today.day, settings: settings) {
            return LockOutcome(reason: .dayOff, until: today.end)
        }
        // The pass screen's own reading, so two uses in one week (two
        // devices offline) open the apps for the earlier one's hour only.
        if let pass = PassRules.running(uses: input.passUses, at: input.now) {
            return LockOutcome(reason: .passRunning, until: pass.endsAt)
        }
        // A record for another day (one the caller read before the day
        // turned) says nothing about today. Today is still open even if
        // its record was closed, as when a move west takes the phone back
        // into a day that already ended: its commits decide, not the close.
        var record = input.today.flatMap { $0.day == today.day ? $0 : nil } ?? DayRecord(day: today.day)
        record.close = nil
        if try DayProgress.isGoalMet(record, settings: settings, timeZone: input.timeZone) {
            return LockOutcome(reason: .goalMet, until: today.end)
        }
        let installed = installedAccounts(settings)
        let reason: LockReason = installed.allSatisfy { $0.state == .needsReconnect } ? .reconnect : .goalNotMet
        return LockOutcome(reason: reason, until: today.end)
    }

    /// Why this device can't lock at all, or `nil` once it is set up and
    /// working: onboarding finished, picked apps and a linked GitHub
    /// account, with Screen Time still allowed and the picks still readable.
    /// Onboarding not finished, no picks, or no linked account the GitHub
    /// App is installed for is "not set up"; picks with Screen Time turned
    /// off is "Screen Time off".
    public static func setupProblem(device: DeviceSetup, appsReadable: Bool, settings: UserSettings,
                                    setupFinished: Bool) -> LockReason? {
        guard setupFinished, device.appSelection != nil, !installedAccounts(settings).isEmpty else { return .notSetUp }
        guard device.screenTimeAllowed else { return .screenTimeOff }
        guard appsReadable else { return .appsUnreadable }
        return nil
    }

    /// The accounts linked now: every one not removed.
    static func linkedAccounts(_ settings: UserSettings) -> [LinkedAccount] {
        settings.accounts.filter { $0.removedAt == nil }
    }

    /// The linked accounts the GitHub App is installed for. One installed
    /// nowhere has nothing to reconnect, so it counts as not connected: the
    /// app offers Connect GitHub (`Problem.current`) and nothing locks.
    public static func installedAccounts(_ settings: UserSettings) -> [LinkedAccount] {
        linkedAccounts(settings).filter { $0.state != .appNotInstalled }
    }
}
