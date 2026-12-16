// Device.swift
import Foundation

/// How this device is set up. Kept on this device only: Screen Time
/// permission, picked apps and push registration are granted per device.
public struct DeviceSetup: Codable, Equatable, Sendable {
    /// Made once on install, never synced, and sent to the Worker so a new
    /// push token replaces the device's old one.
    public var deviceID: UUID
    public var screenTimeAllowed: Bool
    /// The encoded `FamilyActivitySelection`: picked apps, categories and
    /// websites. `nil` until the user picks.
    public var appSelection: Data?
    /// The APNs token, hex.
    public var pushToken: String?
    public var pushEnvironment: PushEnvironment?
    /// "Notify on this device". Off to start on a second device.
    public var notifyOnThisDevice: Bool
    public var unknown = UnknownFields()

    public init(deviceID: UUID, screenTimeAllowed: Bool = false, appSelection: Data? = nil,
                pushToken: String? = nil, pushEnvironment: PushEnvironment? = nil,
                notifyOnThisDevice: Bool = false) {
        self.deviceID = deviceID
        self.screenTimeAllowed = screenTimeAllowed
        self.appSelection = appSelection
        self.pushToken = pushToken
        self.pushEnvironment = pushEnvironment
        self.notifyOnThisDevice = notifyOnThisDevice
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case deviceID, screenTimeAllowed, appSelection, pushToken, pushEnvironment, notifyOnThisDevice
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try c.decode(UUID.self, forKey: .deviceID)
        screenTimeAllowed = try c.decode(Bool.self, forKey: .screenTimeAllowed)
        appSelection = try c.decodeIfPresent(Data.self, forKey: .appSelection)
        pushToken = try c.decodeIfPresent(String.self, forKey: .pushToken)
        pushEnvironment = try c.decodeIfPresent(PushEnvironment.self, forKey: .pushEnvironment)
        notifyOnThisDevice = try c.decode(Bool.self, forKey: .notifyOnThisDevice)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviceID, forKey: .deviceID)
        try c.encode(screenTimeAllowed, forKey: .screenTimeAllowed)
        try c.encodeIfPresent(appSelection, forKey: .appSelection)
        try c.encodeIfPresent(pushToken, forKey: .pushToken)
        try c.encodeIfPresent(pushEnvironment, forKey: .pushEnvironment)
        try c.encode(notifyOnThisDevice, forKey: .notifyOnThisDevice)
        try unknown.encode(to: encoder)
    }
}

/// This device's bookkeeping with the Worker. Kept on this device only.
public struct DeviceMarkers: Codable, Equatable, Sendable {
    /// When this device last caught up from the Worker's log.
    public var lastCatchUpAt: Date?
    /// The log's `asOf` from the last catch-up: the next one asks for what
    /// was written since.
    public var logAsOf: Date?
    /// When this device last registered with the Worker, and how it went.
    public var lastRegisteredAt: Date?
    public var registrationError: ErrorCode?
    /// The device state the Worker last accepted, so it is sent only when it
    /// changes, and sent again after a failure.
    public var reportedState: DeviceStateRequest?
    /// The latest "commits didn't count" notice, and when it arrived.
    public var uncounted: UncountedNotice?
    public var uncountedReceivedAt: Date?
    /// The last lock decision, for the shield to show.
    public var lastLock: LockOutcome?
    public var unknown = UnknownFields()

    public init() {}

    enum CodingKeys: String, CodingKey, CaseIterable {
        case lastCatchUpAt, logAsOf, lastRegisteredAt, registrationError, reportedState,
             uncounted, uncountedReceivedAt, lastLock
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastCatchUpAt = try c.decodeIfPresent(Date.self, forKey: .lastCatchUpAt)
        logAsOf = try c.decodeIfPresent(Date.self, forKey: .logAsOf)
        lastRegisteredAt = try c.decodeIfPresent(Date.self, forKey: .lastRegisteredAt)
        registrationError = try c.decodeIfPresent(ErrorCode.self, forKey: .registrationError)
        reportedState = try c.decodeIfPresent(DeviceStateRequest.self, forKey: .reportedState)
        uncounted = try c.decodeIfPresent(UncountedNotice.self, forKey: .uncounted)
        uncountedReceivedAt = try c.decodeIfPresent(Date.self, forKey: .uncountedReceivedAt)
        lastLock = try c.decodeIfPresent(LockOutcome.self, forKey: .lastLock)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(lastCatchUpAt, forKey: .lastCatchUpAt)
        try c.encodeIfPresent(logAsOf, forKey: .logAsOf)
        try c.encodeIfPresent(lastRegisteredAt, forKey: .lastRegisteredAt)
        try c.encodeIfPresent(registrationError, forKey: .registrationError)
        try c.encodeIfPresent(reportedState, forKey: .reportedState)
        try c.encodeIfPresent(uncounted, forKey: .uncounted)
        try c.encodeIfPresent(uncountedReceivedAt, forKey: .uncountedReceivedAt)
        try c.encodeIfPresent(lastLock, forKey: .lastLock)
        try unknown.encode(to: encoder)
    }
}

/// The subscription as RevenueCat last reported it, kept in shared storage
/// so the extensions can decide without RevenueCat. Kept on this device:
/// each device reads it from the App Store.
public struct SubscriptionState: Codable, Equatable, Sendable {
    public enum Status: String, Codable, CaseIterable, Sendable {
        /// Never subscribed.
        case none
        case trial
        case active
        /// A renewal failed; Apple's billing grace period keeps it working.
        case gracePeriod
        /// A renewal failed and the grace period is over; Apple still retries.
        case billingRetry
        case expired
    }

    public var status: Status
    /// When the current period ends.
    public var expiresAt: Date?
    /// When Apple's billing grace period ends, during a payment problem.
    public var gracePeriodEndsAt: Date?
    /// When this was read from RevenueCat.
    public var checkedAt: Date
    public var unknown = UnknownFields()

    public init(status: Status, expiresAt: Date? = nil, gracePeriodEndsAt: Date? = nil, checkedAt: Date) {
        self.status = status
        self.expiresAt = expiresAt
        self.gracePeriodEndsAt = gracePeriodEndsAt
        self.checkedAt = checkedAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case status, expiresAt, gracePeriodEndsAt, checkedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(Status.self, forKey: .status)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        gracePeriodEndsAt = try c.decodeIfPresent(Date.self, forKey: .gracePeriodEndsAt)
        checkedAt = try c.decode(Date.self, forKey: .checkedAt)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(expiresAt, forKey: .expiresAt)
        try c.encodeIfPresent(gracePeriodEndsAt, forKey: .gracePeriodEndsAt)
        try c.encode(checkedAt, forKey: .checkedAt)
        try unknown.encode(to: encoder)
    }
}
