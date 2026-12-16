// Synced.swift
import Foundation

/// One use of the emergency pass. One pass per person per week, synced:
/// two uses in the same week (two devices offline) merge into one.
public struct PassUse: Codable, Equatable, Sendable {
    /// The pass week, named by its Monday. The week starts at the day end.
    public var week: DayKey
    public var startedAt: Date
    /// One hour after `startedAt`.
    public var endsAt: Date
    /// The `DeviceSetup.deviceID` it was used on.
    public var usedOn: UUID?
    public var unknown = UnknownFields()

    public init(week: DayKey, startedAt: Date, endsAt: Date, usedOn: UUID? = nil) {
        self.week = week
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.usedOn = usedOn
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case week, startedAt, endsAt, usedOn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = try c.decode(DayKey.self, forKey: .week)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        endsAt = try c.decode(Date.self, forKey: .endsAt)
        usedOn = try c.decodeIfPresent(UUID.self, forKey: .usedOn)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(week, forKey: .week)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(endsAt, forKey: .endsAt)
        try c.encodeIfPresent(usedOn, forKey: .usedOn)
        try unknown.encode(to: encoder)
    }
}

/// Small synced markers that screens need, kept in one record.
public struct SyncedMarkers: Codable, Equatable, Sendable {
    /// The last day of a streak whose end the user has seen.
    public var streakEndedSeen: Stamped<DayKey?>
    /// "Start fresh": history before this day is hidden, not deleted.
    public var startFresh: Stamped<DayKey?>
    /// The last time the App Store review prompt was asked for.
    public var lastReviewPromptAt: Date?
    /// Dismissed messages (cards, banners), by ID, with when.
    public var dismissedMessages: [String: Date]
    public var unknown = UnknownFields()

    public init(streakEndedSeen: Stamped<DayKey?> = .initial(nil),
                startFresh: Stamped<DayKey?> = .initial(nil),
                lastReviewPromptAt: Date? = nil,
                dismissedMessages: [String: Date] = [:]) {
        self.streakEndedSeen = streakEndedSeen
        self.startFresh = startFresh
        self.lastReviewPromptAt = lastReviewPromptAt
        self.dismissedMessages = dismissedMessages
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case streakEndedSeen, startFresh, lastReviewPromptAt, dismissedMessages
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        streakEndedSeen = try c.decodeIfPresent(Stamped<DayKey?>.self, forKey: .streakEndedSeen) ?? .initial(nil)
        startFresh = try c.decodeIfPresent(Stamped<DayKey?>.self, forKey: .startFresh) ?? .initial(nil)
        lastReviewPromptAt = try c.decodeIfPresent(Date.self, forKey: .lastReviewPromptAt)
        dismissedMessages = try c.decodeIfPresent([String: Date].self, forKey: .dismissedMessages) ?? [:]
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(streakEndedSeen, forKey: .streakEndedSeen)
        try c.encode(startFresh, forKey: .startFresh)
        try c.encodeIfPresent(lastReviewPromptAt, forKey: .lastReviewPromptAt)
        try c.encode(dismissedMessages, forKey: .dismissedMessages)
        try unknown.encode(to: encoder)
    }
}

/// The orgs, accounts and repos the filter screens list, as GitHub last
/// reported them. Synced, so a device without a GitHub token shows the list
/// with the time it was last updated.
public struct RepoCatalog: Codable, Equatable, Sendable {
    public struct Owner: Codable, Equatable, Sendable {
        public var login: String
        public var isOrganization: Bool

        public init(login: String, isOrganization: Bool) {
            self.login = login
            self.isOrganization = isOrganization
        }
    }

    public struct Repo: Codable, Equatable, Sendable {
        /// "owner/name", as GitHub spells it.
        public var fullName: String
        public var isPrivate: Bool

        public init(fullName: String, isPrivate: Bool) {
            self.fullName = fullName
            self.isPrivate = isPrivate
        }
    }

    public var owners: [Owner]
    public var repos: [Repo]
    /// When the list was last read from GitHub; `nil` if it never was.
    public var updatedAt: Date?
    public var unknown = UnknownFields()

    public init(owners: [Owner] = [], repos: [Repo] = [], updatedAt: Date? = nil) {
        self.owners = owners
        self.repos = repos
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case owners, repos, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        owners = try c.decode([Owner].self, forKey: .owners)
        repos = try c.decode([Repo].self, forKey: .repos)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(owners, forKey: .owners)
        try c.encode(repos, forKey: .repos)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try unknown.encode(to: encoder)
    }
}
