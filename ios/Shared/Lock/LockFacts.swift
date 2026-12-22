// LockFacts.swift
import Foundation

/// What the store holds that the lock decision reads, apart from the days.
/// `input` turns it into what `LockDecision` takes: the one place that says
/// what goes into the decision, for the run that acts (`LockEnforcer`) and
/// for a screen asking first what a change would do (`outcome`). Pure.
public struct LockFacts: Sendable {
    /// A screen changes these to ask about settings not saved yet.
    public var settings: UserSettings
    let subscription: SubscriptionState?
    /// This device's setup. Its picks are `nil` when they read back empty.
    let device: DeviceSetup
    /// Whether the picks could be read back.
    let appsReadable: Bool
    let passUses: [PassUse]
    /// Whether onboarding finished on this device.
    let setupFinished: Bool

    /// - Parameter readPicks: Reads back `DeviceSetup.appSelection`
    ///   (`LockPicks.read`).
    public init(settings: UserSettings, subscription: SubscriptionState?, device: DeviceSetup, passUses: [PassUse],
                setupFinished: Bool, readPicks: (Data) -> PicksReading) {
        let picks = device.appSelection.map(readPicks)
        var device = device
        // Picks that read back empty are no picks: not set up.
        if picks == .empty { device.appSelection = nil }
        self.settings = settings
        self.subscription = subscription
        self.device = device
        self.appsReadable = picks != .unreadable
        self.passUses = passUses
        self.setupFinished = setupFinished
    }

    /// What the decision reads at `now`. `day` gives a day's record, filed
    /// by the current day end and time zone.
    func input(now: Date, timeZone: TimeZone, day: (DayKey) throws -> DayRecord?) throws -> LockInput {
        let today = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day
        return LockInput(now: now, timeZone: timeZone, device: device, appsReadable: appsReadable,
                         settings: settings, today: try day(today), subscription: subscription, passUses: passUses)
    }

    /// What a run at `now` would decide if the store held these facts and
    /// `days`, without saving anything. `dayEnd` is the one `days` were last
    /// filed by: when the facts move it, the days around now are filed again
    /// first, as the run does (`DayRefiler`), so a commit counts on the day
    /// it would then fall in.
    public func outcome(days: [DayRecord], filedBy dayEnd: DayEnd, now: Date,
                        timeZone: TimeZone) throws -> LockOutcome {
        func stored(_ day: DayKey) -> DayRecord { days.last { $0.day == day } ?? DayRecord(day: day) }
        let filedBy = DayEndSchedule.Registered(dayEnd: dayEnd, timeZone: timeZone.identifier)
        // As in the run, a failure to file again doesn't stop the decision.
        let refiled = (try? DayRefiler.refiled(since: filedBy, settings: settings, timeZone: timeZone, now: now,
                                               day: stored)) ?? []
        let input = try input(now: now, timeZone: timeZone) { day in
            refiled.first { $0.day == day } ?? stored(day)
        }
        return try LockDecision.decide(input, setupFinished: setupFinished)
    }
}
