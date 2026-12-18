// DayRecord.swift
import Foundation

/// One counted commit, kept on the device and in iCloud.
///
/// A commit pushed to a branch and merged later arrives twice, the second
/// time on the default branch: the record keeps both times, so "Default
/// branch only" counts it on the day it landed and "Any branch" on the day
/// it was first pushed. A squash merge can arrive again with a higher
/// weight. Every merge keeps the earliest of each time and the higher
/// weight, and never lowers one.
public struct CommitRecord: Codable, Equatable, Sendable {
    public var id: CommitID
    /// "owner/name", as GitHub spells it. Compare case-insensitively.
    public var repo: String
    /// The branch it first arrived on.
    public var branch: String
    /// The repo's default branch when it arrived.
    public var defaultBranch: String
    /// The linked accounts it counted for: its author, co-authors, or the
    /// pull request's author for a squash merge.
    public var accounts: [GitHubUserID]
    /// Of `accounts`, those named only in a Co-authored-by line: not its
    /// author, nor the pull request's author for a squash. They stop
    /// counting when co-authored commits are turned off. `nil` when no
    /// version of the commit said, from a sender or app before the field
    /// existed: then every account counts as an author.
    public var coAuthors: [GitHubUserID]?
    /// When GitHub received the push that first brought it, on any branch.
    public var receivedAt: Date
    /// When GitHub received the push that brought it to the default branch.
    public var landedAt: Date?
    /// 1, or a squash merge's pull request commit count.
    public var weight: Int
    public var isSquash: Bool
    /// The first line of the commit message. Kept on the device and in
    /// iCloud, never on the server.
    public var messageLine: String?
    public var unknown = UnknownFields()

    public init(id: CommitID, repo: String, branch: String, defaultBranch: String,
                accounts: [GitHubUserID], coAuthors: [GitHubUserID]? = nil, receivedAt: Date,
                landedAt: Date? = nil, weight: Int = 1, isSquash: Bool = false, messageLine: String? = nil) {
        self.id = id
        self.repo = repo
        self.branch = branch
        self.defaultBranch = defaultBranch
        self.accounts = accounts
        self.coAuthors = coAuthors
        self.receivedAt = receivedAt
        self.landedAt = landedAt
        self.weight = weight
        self.isSquash = isSquash
        self.messageLine = messageLine
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, repo, branch, defaultBranch, accounts, coAuthors, receivedAt, landedAt, weight, isSquash,
             messageLine
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(CommitID.self, forKey: .id)
        repo = try c.decode(String.self, forKey: .repo)
        branch = try c.decode(String.self, forKey: .branch)
        defaultBranch = try c.decode(String.self, forKey: .defaultBranch)
        accounts = try c.decode([GitHubUserID].self, forKey: .accounts)
        coAuthors = try c.decodeIfPresent([GitHubUserID].self, forKey: .coAuthors)
        receivedAt = try c.decode(Date.self, forKey: .receivedAt)
        landedAt = try c.decodeIfPresent(Date.self, forKey: .landedAt)
        weight = try c.decode(Int.self, forKey: .weight)
        guard weight >= 1 else { throw DecodingError.invalid("weight below 1: \(weight)", in: decoder) }
        isSquash = try c.decode(Bool.self, forKey: .isSquash)
        messageLine = try c.decodeIfPresent(String.self, forKey: .messageLine)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(repo, forKey: .repo)
        try c.encode(branch, forKey: .branch)
        try c.encode(defaultBranch, forKey: .defaultBranch)
        try c.encode(accounts, forKey: .accounts)
        try c.encodeIfPresent(coAuthors, forKey: .coAuthors)
        try c.encode(receivedAt, forKey: .receivedAt)
        try c.encodeIfPresent(landedAt, forKey: .landedAt)
        try c.encode(weight, forKey: .weight)
        try c.encode(isSquash, forKey: .isSquash)
        try c.encodeIfPresent(messageLine, forKey: .messageLine)
        try unknown.encode(to: encoder)
    }
}

/// What kind of day it was, decided when it ended.
public enum DayKind: String, Codable, CaseIterable, Sendable {
    /// A day that locked: it needed its goal.
    case counting
    /// A day the user doesn't count: apps stayed open; the streak skips it.
    case dayOff
    /// The subscription had lapsed: apps stayed open; the streak skips it.
    case lapsed
}

/// The day end a close was counted by: the day end, the zone, and when the
/// day-end setting was changed (`UserSettings.dayEnd.changedAt`), the stamp
/// the settings merge picks the day end by.
public struct DayEndBasis: Codable, Equatable, Sendable {
    public var dayEnd: DayEnd
    /// The zone's identifier.
    public var timeZone: String
    public var changedAt: Date
    public var unknown = UnknownFields()

    public init(dayEnd: DayEnd, timeZone: String, changedAt: Date) {
        self.dayEnd = dayEnd
        self.timeZone = timeZone
        self.changedAt = changedAt
    }

    /// The day end in `settings` in `timeZone`.
    public init(_ settings: UserSettings, timeZone: TimeZone) {
        self.init(dayEnd: settings.dayEnd.value, timeZone: timeZone.identifier,
                  changedAt: settings.dayEnd.changedAt)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case dayEnd, timeZone, changedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayEnd = try c.decode(DayEnd.self, forKey: .dayEnd)
        timeZone = try c.decode(String.self, forKey: .timeZone)
        changedAt = try c.decode(Date.self, forKey: .changedAt)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(dayEnd, forKey: .dayEnd)
        try c.encode(timeZone, forKey: .timeZone)
        try c.encode(changedAt, forKey: .changedAt)
        try unknown.encode(to: encoder)
    }
}

/// How a day ended. Written once, when the day ends; later changes to the
/// goal, filters or rules never rewrite it, and commits that arrive late
/// are added to the day without changing it. The one exception: when the
/// day end or the time zone moves, the closed day before today is worked
/// out again by the commits that crossed its end (`DayProgress.movingBounds`),
/// and `countedBy` says which day end it is counted by now.
public struct DayClose: Codable, Equatable, Sendable {
    /// The goal in effect when the day ended.
    public var goal: Int
    /// The day's progress, by the settings in effect when it ended.
    public var counted: Int
    public var kind: DayKind
    public var closedAt: Date
    /// The day end it was counted by, or last worked out again by. `nil` for
    /// a close written before the field existed. Two devices' closes merge
    /// to the one counted by the later-changed day end.
    public var countedBy: DayEndBasis?
    public var unknown = UnknownFields()

    public init(goal: Int, counted: Int, kind: DayKind, closedAt: Date, countedBy: DayEndBasis? = nil) {
        self.goal = goal
        self.counted = counted
        self.kind = kind
        self.closedAt = closedAt
        self.countedBy = countedBy
    }

    /// Whether the goal was met on a day that counted.
    public var met: Bool { kind == .counting && counted >= goal }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case goal, counted, kind, closedAt, countedBy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goal = try c.decode(Int.self, forKey: .goal)
        counted = try c.decode(Int.self, forKey: .counted)
        kind = try c.decode(DayKind.self, forKey: .kind)
        closedAt = try c.decode(Date.self, forKey: .closedAt)
        countedBy = try c.decodeIfPresent(DayEndBasis.self, forKey: .countedBy)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(goal, forKey: .goal)
        try c.encode(counted, forKey: .counted)
        try c.encode(kind, forKey: .kind)
        try c.encode(closedAt, forKey: .closedAt)
        try c.encodeIfPresent(countedBy, forKey: .countedBy)
        try unknown.encode(to: encoder)
    }
}

/// One day of history: its counted commits and how it went. Synced through
/// iCloud; two devices' versions of a day merge as a union of commit IDs.
public struct DayRecord: Codable, Equatable, Sendable {
    public var day: DayKey
    /// Each commit once, in commit ID order.
    public var commits: [CommitRecord]
    /// When the goal was first met that day.
    public var goalMetAt: Date?
    /// When the recap was seen, on any device: it shows once per day.
    public var recapSeenAt: Date?
    /// How the day ended; `nil` while it is still today.
    public var close: DayClose?
    public var unknown = UnknownFields()

    public init(day: DayKey, commits: [CommitRecord] = [], goalMetAt: Date? = nil,
                recapSeenAt: Date? = nil, close: DayClose? = nil) {
        self.day = day
        self.commits = commits
        self.goalMetAt = goalMetAt
        self.recapSeenAt = recapSeenAt
        self.close = close
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, commits, goalMetAt, recapSeenAt, close
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(DayKey.self, forKey: .day)
        commits = try c.decode([CommitRecord].self, forKey: .commits)
        goalMetAt = try c.decodeIfPresent(Date.self, forKey: .goalMetAt)
        recapSeenAt = try c.decodeIfPresent(Date.self, forKey: .recapSeenAt)
        close = try c.decodeIfPresent(DayClose.self, forKey: .close)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(day, forKey: .day)
        try c.encode(commits, forKey: .commits)
        try c.encodeIfPresent(goalMetAt, forKey: .goalMetAt)
        try c.encodeIfPresent(recapSeenAt, forKey: .recapSeenAt)
        try c.encodeIfPresent(close, forKey: .close)
        try unknown.encode(to: encoder)
    }
}
