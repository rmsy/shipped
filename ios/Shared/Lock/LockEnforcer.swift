// LockEnforcer.swift
import Foundation

/// Reads the store, runs `LockDecision` and puts the shield up or takes it
/// down. Every entry point calls `run(_:)`: app open and foreground, a push,
/// background refresh, the shield's button, the day-end and pass-end
/// callbacks, and any change to settings, picks or subscription. Each run
/// decides from scratch, so a missed callback is corrected at the next.
///
/// Each run, in order:
/// 1. Holding the store's lock, so two processes apply their decisions in
///    the order they made them: if the day end or the time zone isn't the
///    one the last run used, files today's and the day before's commits
///    again and works out the closed day before again (`DayRefiler`); on a
///    device that is set up (onboarding finished, `finishSetup`), closes the
///    days that ended without a close (`DayCloser`); decides; applies the
///    shield; and saves the outcome for the shield's screen
///    (`DeviceMarkers.lastLock`). A failure to close a day doesn't stop the
///    decision. If what decides can't be read at all, the shield comes down.
/// 2. Registers the day-end schedule again if the day end or the time zone
///    changed (`DayEndSchedule`). A failure here doesn't change the outcome.
public enum LockEnforcer {
    /// Why the decision is being run. Every trigger decides the same way.
    public enum Trigger: String, Sendable {
        case appOpen
        case push
        case backgroundRefresh
        case shieldButton
        case dayEnd
        case passEnd
        case settingsChanged
    }

    /// Decides now, in the phone's time zone, and applies the outcome.
    @discardableResult
    public static func run(_ trigger: Trigger) throws -> LockOutcome {
        let store: SharedStore
        do {
            store = try SharedStore.open()
        } catch {
            // Nothing can be decided without the store: unlock.
            #if canImport(ManagedSettings) && canImport(FamilyControls)
            ManagedSettingsShield().apply(locked: false, picks: nil)
            #endif
            throw error
        }
        return try run(trigger, store: store)
    }

    /// The same, over `store`: the app passes the store it already opened.
    @discardableResult
    public static func run(_ trigger: Trigger, store: SharedStore) throws -> LockOutcome {
        #if canImport(ManagedSettings) && canImport(FamilyControls) && canImport(DeviceActivity)
        try run(trigger, store: store, now: Date(), timeZone: .current,
                shield: ManagedSettingsShield(), scheduler: DeviceActivityDayEndScheduler())
        #else
        throw ScreenTimeUnavailable()
        #endif
    }

    /// Onboarding finished on this device: from now on it can lock. The app
    /// calls this when the last onboarding step is done. Calling it again
    /// keeps the first time.
    public static func finishSetup(store: SharedStore, at now: Date = Date()) throws {
        try store.update(.lockState) { state in
            if state.setupFinishedAt == nil { state.setupFinishedAt = now }
        }
    }

    /// Screen Time's frameworks aren't on this platform.
    public struct ScreenTimeUnavailable: Error {}

    static func run(_ trigger: Trigger, store: SharedStore, now: Date, timeZone: TimeZone,
                    shield: LockShield, scheduler: DayEndScheduler) throws -> LockOutcome {
        let decided: (outcome: LockOutcome, dayEnd: DayEnd)
        do {
            decided = try decide(store: store, now: now, timeZone: timeZone, shield: shield)
        } catch {
            // What decides can't be read, such as a file from a newer
            // version of the app: unlock rather than leave a lock nothing
            // can lift.
            shield.apply(locked: false, picks: nil)
            throw error
        }
        // Asking the system whether it still holds the schedule costs a
        // call, so only the app opening and the day ending ask.
        try? DayEndSchedule.ensure(dayEnd: decided.dayEnd, timeZone: timeZone, store: store, scheduler: scheduler,
                                   askSystem: trigger == .appOpen || trigger == .dayEnd)
        return decided.outcome
    }

    /// Closes ended days, decides and applies the shield, holding the
    /// store's lock so two processes apply their decisions in the order they
    /// made them. Returns the outcome and the day end it used.
    private static func decide(store: SharedStore, now: Date, timeZone: TimeZone,
                               shield: LockShield) throws -> (outcome: LockOutcome, dayEnd: DayEnd) {
        try store.write { transaction in
            let settings = try transaction.read(.settings)
            let subscription = try transaction.read(.subscription)
            let today = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day
            var device = try transaction.read(.deviceSetup)
            let picks = device.appSelection.map(shield.read)
            // Picks that read back empty are no picks: not set up.
            if picks == .empty { device.appSelection = nil }
            let appsReadable = picks != .unreadable
            let setupFinished = try transaction.read(.lockState).setupFinishedAt != nil

            // Before closing days, so a day that ended under the new day
            // end closes by it. A failure doesn't stop the decision; the
            // next run files again.
            _ = try? DayRefiler.refileIfMoved(transaction, settings: settings, timeZone: timeZone, now: now)
            if LockDecision.setupProblem(device: device, appsReadable: appsReadable, settings: settings,
                                         setupFinished: setupFinished) != .notSetUp {
                // A failure here doesn't stop the decision; the next run
                // tries again.
                _ = try? DayCloser.closeEndedDays(transaction, store: store, settings: settings,
                                                  subscription: subscription, today: today, timeZone: timeZone,
                                                  now: now)
            }
            let outcome = try LockDecision.decide(LockInput(
                now: now, timeZone: timeZone, device: device, appsReadable: appsReadable, settings: settings,
                today: try transaction.read(.day(today)), subscription: subscription,
                passUses: try transaction.read(.passUses)
            ), setupFinished: setupFinished)
            shield.apply(locked: outcome.isLocked, picks: device.appSelection)
            try transaction.update(.deviceMarkers) { $0.lastLock = outcome }
            return (outcome, settings.dayEnd.value)
        }
    }
}
