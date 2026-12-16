// Lock.swift
import Foundation

/// Everything the lock decision reads. `LockDecision` (#98) is pure: the
/// clock and the time zone come in here, never from the system.
public struct LockInput: Sendable {
    public var now: Date
    public var timeZone: TimeZone
    public var device: DeviceSetup
    /// Whether this device's picked apps could be read back. A restored
    /// phone can hold picks it can no longer use.
    public var appsReadable: Bool
    public var settings: UserSettings
    /// Today's record, if anything was counted yet.
    public var today: DayRecord?
    public var subscription: SubscriptionState?
    public var passUses: [PassUse]

    public init(now: Date, timeZone: TimeZone, device: DeviceSetup, appsReadable: Bool,
                settings: UserSettings, today: DayRecord?, subscription: SubscriptionState?,
                passUses: [PassUse]) {
        self.now = now
        self.timeZone = timeZone
        self.device = device
        self.appsReadable = appsReadable
        self.settings = settings
        self.today = today
        self.subscription = subscription
        self.passUses = passUses
    }
}

/// Why apps are locked or unlocked right now. The shield and the app show
/// something different for each.
public enum LockReason: String, Codable, CaseIterable, Sendable {
    // Unlocked:
    /// Screen Time, picked apps or a linked GitHub account is missing.
    case notSetUp
    /// Screen Time access was turned off after setup.
    case screenTimeOff
    /// The picked apps can't be read back, as on a restored phone.
    case appsUnreadable
    /// The subscription ended, after Apple's grace period.
    case subscriptionEnded
    case dayOff
    case passRunning
    case goalMet
    // Locked:
    case goalNotMet
    /// Every linked account needs reconnecting.
    case reconnect

    public var isLocked: Bool { self == .goalNotMet || self == .reconnect }
}

/// The lock decision's answer.
public struct LockOutcome: Codable, Equatable, Sendable {
    public var reason: LockReason
    /// When this outcome ends by itself, such as the pass ending or the day
    /// ending; `nil` if only an event can change it.
    public var until: Date?

    public init(reason: LockReason, until: Date? = nil) {
        self.reason = reason
        self.until = until
    }

    public var isLocked: Bool { reason.isLocked }
}
