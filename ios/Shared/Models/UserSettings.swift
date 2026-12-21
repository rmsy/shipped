// UserSettings.swift
import Foundation

/// A setting's value with the time it last changed. When two devices change
/// the same setting, the most recent change wins.
public struct Stamped<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var value: Value
    public var changedAt: Date

    public init(_ value: Value, changedAt: Date) {
        self.value = value
        self.changedAt = changedAt
    }

    /// A default that any real change wins over.
    public static func initial(_ value: Value) -> Stamped { Stamped(value, changedAt: .distantPast) }
}

public enum Weekday: String, Codable, CaseIterable, Comparable, Sendable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool {
        let order = allCases
        return (order.firstIndex(of: lhs) ?? 0) < (order.firstIndex(of: rhs) ?? 0)
    }
}

/// Which days lock. At least one day stays on; the others are days off.
public struct CountingDays: Codable, Equatable, Sendable {
    public let days: Set<Weekday>

    public init?(_ days: Set<Weekday>) {
        guard !days.isEmpty else { return nil }
        self.days = days
    }

    /// Monday to Friday, the days that count to start.
    public static let weekdays = CountingDays(uncheckedDays: [.monday, .tuesday, .wednesday, .thursday, .friday])

    private init(uncheckedDays: Set<Weekday>) { days = uncheckedDays }

    public init(from decoder: Decoder) throws {
        let days = Set(try decoder.singleValueContainer().decode([Weekday].self))
        guard let value = CountingDays(days) else { throw DecodingError.invalid("no counting days", in: decoder) }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(days.sorted())
    }
}

/// When the day ends and apps lock again, in minutes after local midnight.
public struct DayEnd: Codable, Hashable, Sendable {
    public let minutesAfterMidnight: Int

    public init?(minutesAfterMidnight: Int) {
        guard (0..<24 * 60).contains(minutesAfterMidnight) else { return nil }
        self.minutesAfterMidnight = minutesAfterMidnight
    }

    /// 4:00 AM, the day end to start.
    public static let fourAM = DayEnd(checkedMinutes: 4 * 60)

    private init(checkedMinutes: Int) { minutesAfterMidnight = checkedMinutes }

    public init(from decoder: Decoder) throws {
        let minutes = try decoder.singleValueContainer().decode(Int.self)
        guard let value = DayEnd(minutesAfterMidnight: minutes) else {
            throw DecodingError.invalid("day end out of range: \(minutes)", in: decoder)
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(minutesAfterMidnight)
    }
}

/// Which pushes count: "Default branch only" counts a commit when it lands
/// on the repo's default branch; "Any branch" as soon as it is pushed.
public enum BranchRule: String, Codable, CaseIterable, Sendable {
    case defaultBranchOnly
    case anyBranch
}

/// How often Shipped notifies.
public enum NotificationChoice: String, Codable, CaseIterable, Sendable {
    case everyCommit
    case bigMoments
    case never
}

/// The commit goal: commits per day, at least 1.
public enum CommitGoal {
    public static let range = 1...100
    /// The goal before the user makes their promise.
    public static let initial = 1
}

/// Everything the user sets, synced through iCloud. Each setting carries the
/// time it last changed.
///
/// What counts, by org and repo: an org or account with no switch counts.
/// A repo's own setting wins over its owner's switch; a repo with none
/// follows its owner, including repos added later and repos not in the
/// list. Keys are lower case: "owner" for `ownerSwitches`, "owner/name" for
/// `repoSwitches` and `repoBranchRules`.
public struct UserSettings: Codable, Equatable, Sendable {
    /// Commits per day, within `CommitGoal.range`.
    public var goal: Stamped<Int>
    public var dayEnd: Stamped<DayEnd>
    public var countingDays: Stamped<CountingDays>
    /// The global branch rule.
    public var branchRule: Stamped<BranchRule>
    /// A repo's own branch rule; `nil` follows the global rule again.
    public var repoBranchRules: [String: Stamped<BranchRule?>]
    /// One switch per org or account; `false` stops its repos counting.
    public var ownerSwitches: [String: Stamped<Bool>]
    /// A repo's own on or off; `nil` follows its owner again.
    public var repoSwitches: [String: Stamped<Bool?>]
    /// Whether commits the user co-authored count.
    public var coAuthored: Stamped<Bool>
    public var notifications: Stamped<NotificationChoice>
    /// Linked GitHub accounts, removed ones included (see `LinkedAccount`).
    public var accounts: [LinkedAccount]
    /// "Don't show again" on the "commits didn't count" card.
    public var uncountedCardOff: Stamped<Bool>
    /// "Not my email" on that card: the email and when it was dismissed.
    public var uncountedEmailsDismissed: [String: Date]
    public var unknown = UnknownFields()

    public init(goal: Stamped<Int> = .initial(CommitGoal.initial),
                dayEnd: Stamped<DayEnd> = .initial(.fourAM),
                countingDays: Stamped<CountingDays> = .initial(.weekdays),
                branchRule: Stamped<BranchRule> = .initial(.defaultBranchOnly),
                repoBranchRules: [String: Stamped<BranchRule?>] = [:],
                ownerSwitches: [String: Stamped<Bool>] = [:],
                repoSwitches: [String: Stamped<Bool?>] = [:],
                coAuthored: Stamped<Bool> = .initial(true),
                notifications: Stamped<NotificationChoice> = .initial(.never),
                accounts: [LinkedAccount] = [],
                uncountedCardOff: Stamped<Bool> = .initial(false),
                uncountedEmailsDismissed: [String: Date] = [:]) {
        self.goal = goal
        self.dayEnd = dayEnd
        self.countingDays = countingDays
        self.branchRule = branchRule
        self.repoBranchRules = repoBranchRules
        self.ownerSwitches = ownerSwitches
        self.repoSwitches = repoSwitches
        self.coAuthored = coAuthored
        self.notifications = notifications
        self.accounts = accounts
        self.uncountedCardOff = uncountedCardOff
        self.uncountedEmailsDismissed = uncountedEmailsDismissed
    }

    /// The settings a new user starts with.
    public static let initial = UserSettings()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case goal, dayEnd, countingDays, branchRule, repoBranchRules, ownerSwitches,
             repoSwitches, coAuthored, notifications, accounts, uncountedCardOff,
             uncountedEmailsDismissed
    }

    /// A setting that is missing takes its initial value, so settings written
    /// before a field existed still read.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let start = UserSettings.initial
        goal = try c.decodeIfPresent(Stamped<Int>.self, forKey: .goal) ?? start.goal
        guard CommitGoal.range.contains(goal.value) else {
            throw DecodingError.invalid("goal out of range: \(goal.value)", in: decoder)
        }
        dayEnd = try c.decodeIfPresent(Stamped<DayEnd>.self, forKey: .dayEnd) ?? start.dayEnd
        countingDays = try c.decodeIfPresent(Stamped<CountingDays>.self, forKey: .countingDays)
            ?? start.countingDays
        branchRule = try c.decodeIfPresent(Stamped<BranchRule>.self, forKey: .branchRule)
            ?? start.branchRule
        repoBranchRules = try c.decodeIfPresent([String: Stamped<BranchRule?>].self, forKey: .repoBranchRules)
            ?? [:]
        ownerSwitches = try c.decodeIfPresent([String: Stamped<Bool>].self, forKey: .ownerSwitches) ?? [:]
        repoSwitches = try c.decodeIfPresent([String: Stamped<Bool?>].self, forKey: .repoSwitches) ?? [:]
        coAuthored = try c.decodeIfPresent(Stamped<Bool>.self, forKey: .coAuthored) ?? start.coAuthored
        notifications = try c.decodeIfPresent(Stamped<NotificationChoice>.self, forKey: .notifications)
            ?? start.notifications
        accounts = try c.decodeIfPresent([LinkedAccount].self, forKey: .accounts) ?? []
        uncountedCardOff = try c.decodeIfPresent(Stamped<Bool>.self, forKey: .uncountedCardOff)
            ?? start.uncountedCardOff
        uncountedEmailsDismissed = try c.decodeIfPresent([String: Date].self, forKey: .uncountedEmailsDismissed)
            ?? [:]
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(goal, forKey: .goal)
        try c.encode(dayEnd, forKey: .dayEnd)
        try c.encode(countingDays, forKey: .countingDays)
        try c.encode(branchRule, forKey: .branchRule)
        try c.encode(repoBranchRules, forKey: .repoBranchRules)
        try c.encode(ownerSwitches, forKey: .ownerSwitches)
        try c.encode(repoSwitches, forKey: .repoSwitches)
        try c.encode(coAuthored, forKey: .coAuthored)
        try c.encode(notifications, forKey: .notifications)
        try c.encode(accounts, forKey: .accounts)
        try c.encode(uncountedCardOff, forKey: .uncountedCardOff)
        try c.encode(uncountedEmailsDismissed, forKey: .uncountedEmailsDismissed)
        try unknown.encode(to: encoder)
    }
}

/// A linked GitHub account. Removing one keeps its entry with `removedAt`,
/// so a removal on one device stays removed when devices merge.
public struct LinkedAccount: Codable, Equatable, Sendable {
    public enum State: String, Codable, CaseIterable, Sendable {
        case active
        /// GitHub no longer lets Shipped read this account.
        case needsReconnect
        /// The account reaches no installation of the GitHub App, so there
        /// is nothing to reconnect: it counts as not connected.
        case appNotInstalled
    }

    public var id: GitHubUserID
    /// The username, as GitHub spells it today.
    public var login: String
    public var state: State
    public var linkedAt: Date
    public var removedAt: Date?
    /// The `DeviceSetup.deviceID` of the device that connected it. Never
    /// shown: copy doesn't say which device connected first.
    public var connectedBy: UUID?
    /// When `login`, `state` or `removedAt` last changed.
    public var changedAt: Date
    public var unknown = UnknownFields()

    public init(id: GitHubUserID, login: String, state: State = .active, linkedAt: Date,
                removedAt: Date? = nil, connectedBy: UUID? = nil, changedAt: Date) {
        self.id = id
        self.login = login
        self.state = state
        self.linkedAt = linkedAt
        self.removedAt = removedAt
        self.connectedBy = connectedBy
        self.changedAt = changedAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, login, state, linkedAt, removedAt, connectedBy, changedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(GitHubUserID.self, forKey: .id)
        login = try c.decode(String.self, forKey: .login)
        state = try c.decode(State.self, forKey: .state)
        linkedAt = try c.decode(Date.self, forKey: .linkedAt)
        removedAt = try c.decodeIfPresent(Date.self, forKey: .removedAt)
        connectedBy = try c.decodeIfPresent(UUID.self, forKey: .connectedBy)
        changedAt = try c.decode(Date.self, forKey: .changedAt)
        unknown = try UnknownFields(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(login, forKey: .login)
        try c.encode(state, forKey: .state)
        try c.encode(linkedAt, forKey: .linkedAt)
        try c.encodeIfPresent(removedAt, forKey: .removedAt)
        try c.encodeIfPresent(connectedBy, forKey: .connectedBy)
        try c.encode(changedAt, forKey: .changedAt)
        try unknown.encode(to: encoder)
    }
}
