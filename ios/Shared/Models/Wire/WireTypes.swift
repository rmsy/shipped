// WireTypes.swift
import Foundation

// The Swift side of the wire formats the app and the Worker share. The Zod
// schemas in worker/src/contract.ts are the other side, and
// contract/README.md describes each format and the rule for changing one.
// Both test suites decode the fixtures in contract/fixtures/.
//
// Encode and decode these with `ContractCoding.wireEncoder()` and
// `decoder()`: times are whole Unix seconds, and an optional field
// with no value is left out.

public enum PushEnvironment: String, Codable, CaseIterable, Sendable {
    case production
    case sandbox
}

/// What a device wants to hear from the Worker: the user's notification
/// choice, or `.never` when this device's switch or iOS turned notifications
/// off. Its own type, so a new settings choice doesn't change the wire.
public enum PushMode: String, Codable, CaseIterable, Sendable {
    case everyCommit
    case bigMoments
    case never
}

/// A linked account's state on the Worker.
public enum AccountState: String, Codable, CaseIterable, Sendable {
    case active
    case needsReconnect
    /// The account reaches no installation of the GitHub App.
    case appNotInstalled
    /// Removed on another device; the Worker says so before iCloud does.
    case removed
}

public struct WireAccount: Codable, Equatable, Sendable {
    public var id: GitHubUserID
    public var login: String
    public var state: AccountState

    public init(id: GitHubUserID, login: String, state: AccountState) {
        self.id = id
        self.login = login
        self.state = state
    }
}

/// One counted commit, as the push and the log carry it. See
/// `CommitRecord` for what each field means.
public struct WireCommit: Codable, Equatable, Sendable {
    public var id: CommitID
    public var repo: String
    public var branch: String
    public var defaultBranch: String
    public var receivedAt: Date
    public var landedAt: Date?
    public var weight: Int
    public var squash: Bool
    public var accounts: [GitHubUserID]
    /// Of `accounts`, those that only co-authored it. The Worker always
    /// sends it; `nil` when a sender from before the field left it out.
    public var coAuthors: [GitHubUserID]?
    /// The first line of the commit message: in the push only, never in
    /// the log.
    public var message: String?

    public init(id: CommitID, repo: String, branch: String, defaultBranch: String,
                receivedAt: Date, landedAt: Date? = nil, weight: Int = 1, squash: Bool = false,
                accounts: [GitHubUserID], coAuthors: [GitHubUserID]? = nil, message: String? = nil) {
        self.id = id
        self.repo = repo
        self.branch = branch
        self.defaultBranch = defaultBranch
        self.receivedAt = receivedAt
        self.landedAt = landedAt
        self.weight = weight
        self.squash = squash
        self.accounts = accounts
        self.coAuthors = coAuthors
        self.message = message
    }
}

/// "Commits didn't count": commits the user pushed whose author email
/// matches no GitHub account.
public struct UncountedNotice: Codable, Equatable, Sendable {
    /// The linked account that pushed.
    public var account: GitHubUserID
    public var count: Int
    /// At most three of the emails.
    public var emails: [String]

    public init(account: GitHubUserID, count: Int, emails: [String]) {
        self.account = account
        self.count = count
        self.emails = emails
    }
}

/// The silent push's payload, under `PushPayload.key` beside `aps`.
public struct PushPayload: Codable, Equatable, Sendable {
    public static let key = "shipped"
    public static let version = 1

    public var v: Int
    public var commits: [WireCommit]
    /// Something was left out to fit Apple's size limit: catch up from the log.
    public var more: Bool
    public var uncounted: UncountedNotice?
    /// Accounts whose state changed.
    public var accounts: [WireAccount]?

    public init(commits: [WireCommit], more: Bool = false, uncounted: UncountedNotice? = nil,
                accounts: [WireAccount]? = nil) {
        self.v = Self.version
        self.commits = commits
        self.more = more
        self.uncounted = uncounted
        self.accounts = accounts
    }

    enum CodingKeys: String, CodingKey {
        case v, commits, more, uncounted, accounts
    }

    /// Refuses a version this app doesn't know, so the device catches up
    /// from the log instead.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = try c.decode(Int.self, forKey: .v)
        guard v == Self.version else {
            throw DecodingError.invalid("unknown push payload version \(v)", in: decoder)
        }
        commits = try c.decode([WireCommit].self, forKey: .commits)
        more = try c.decode(Bool.self, forKey: .more)
        uncounted = try c.decodeIfPresent(UncountedNotice.self, forKey: .uncounted)
        accounts = try c.decodeIfPresent([WireAccount].self, forKey: .accounts)
    }

    /// Reads the payload from a remote notification's `userInfo`.
    public static func decode(fromUserInfo userInfo: [AnyHashable: Any]) throws -> PushPayload {
        // `JSONSerialization` raises an uncatchable exception for anything
        // but an object or array, so refuse other values first.
        guard let value = userInfo[key] as? [String: Any] else {
            throw DecodingError.valueNotFound(PushPayload.self,
                                              .init(codingPath: [], debugDescription: "no \(key) object"))
        }
        let data = try JSONSerialization.data(withJSONObject: value)
        return try ContractCoding.decoder().decode(PushPayload.self, from: data)
    }
}

/// `GET /log`: the commits of the last 7 days for the presented link keys.
public struct LogResponse: Codable, Equatable, Sendable {
    public static let version = 1

    public var v: Int
    /// Send this back as `since` to fetch only what was written after it.
    public var asOf: Date
    /// Commits written or changed since `since`, without messages.
    public var commits: [WireCommit]
    /// The accounts whose keys were valid; a refused key has no entry.
    public var accounts: [WireAccount]

    public init(asOf: Date, commits: [WireCommit], accounts: [WireAccount]) {
        self.v = Self.version
        self.asOf = asOf
        self.commits = commits
        self.accounts = accounts
    }

    enum CodingKeys: String, CodingKey {
        case v, asOf, commits, accounts
    }

    /// Refuses a version this app doesn't know.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = try c.decode(Int.self, forKey: .v)
        guard v == Self.version else {
            throw DecodingError.invalid("unknown log version \(v)", in: decoder)
        }
        asOf = try c.decode(Date.self, forKey: .asOf)
        commits = try c.decode([WireCommit].self, forKey: .commits)
        accounts = try c.decode([WireAccount].self, forKey: .accounts)
    }

    /// The header that carries link keys, separated by commas. Never put
    /// them in a URL.
    public static let linkKeysHeader = "Shipped-Link-Keys"
}

/// `POST /accounts/connect`: the user token from Shipped's own sign-in.
/// The link keys the device holds may go in the header (#317).
public struct ConnectRequest: Codable, Equatable, Sendable {
    public var githubToken: String
    /// True when the device's settings mark the account removed: the Worker
    /// finishes that removal first, so every older key stops working, then
    /// links it anew with a new key (#419). Left out otherwise.
    public var afterRemoval: Bool?

    public init(githubToken: String, afterRemoval: Bool? = nil) {
        self.githubToken = githubToken
        self.afterRemoval = afterRemoval
    }
}

public struct ConnectResponse: Codable, Equatable, Sendable {
    public var account: WireAccount
    /// A new key, or nil when one the device sent is already the
    /// account's: the device keeps that one (#317).
    public var linkKey: LinkKey?

    public init(account: WireAccount, linkKey: LinkKey?) {
        self.account = account
        self.linkKey = linkKey
    }
}

/// `POST /accounts/:id/refresh`, with the link key in the header.
public struct RefreshRequest: Codable, Equatable, Sendable {
    public var githubToken: String

    public init(githubToken: String) { self.githubToken = githubToken }
}

public struct RefreshResponse: Codable, Equatable, Sendable {
    public var account: WireAccount

    public init(account: WireAccount) { self.account = account }
}

/// `POST /device/register`: replaces the device's links with these keys.
public struct RegisterRequest: Codable, Equatable, Sendable {
    public var deviceId: UUID
    /// The APNs token, hex.
    public var pushToken: String
    public var environment: PushEnvironment
    public var linkKeys: [LinkKey]

    public init(deviceId: UUID, pushToken: String, environment: PushEnvironment, linkKeys: [LinkKey]) {
        self.deviceId = deviceId
        self.pushToken = pushToken
        self.environment = environment
        self.linkKeys = linkKeys
    }
}

/// Why the Worker refused one link key at registration.
public enum RefusedKeyCode: String, Codable, CaseIterable, Sendable {
    case badLinkKey
    case needsReconnect
    case appNotInstalled
}

/// The answer for one link key, in the order the keys were sent.
public enum RegisterResult: Codable, Equatable, Sendable {
    case linked(WireAccount)
    case refused(RefusedKeyCode)

    enum CodingKeys: String, CodingKey {
        case status, account, code
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .status) {
        case "linked": self = .linked(try c.decode(WireAccount.self, forKey: .account))
        case "refused": self = .refused(try c.decode(RefusedKeyCode.self, forKey: .code))
        case let status: throw DecodingError.invalid("unknown register status \(status)", in: decoder)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .linked(let account):
            try c.encode("linked", forKey: .status)
            try c.encode(account, forKey: .account)
        case .refused(let code):
            try c.encode("refused", forKey: .status)
            try c.encode(code, forKey: .code)
        }
    }
}

public struct RegisterResponse: Codable, Equatable, Sendable {
    public var results: [RegisterResult]

    public init(results: [RegisterResult]) { self.results = results }
}

/// `PUT /device/state`, with the link keys in the header. Stored exactly
/// as sent: a field left out clears it.
public struct DeviceStateRequest: Codable, Equatable, Sendable {
    public var deviceId: UUID
    public var pushMode: PushMode
    /// Today's goal is met until this time, the next day end.
    public var goalMetUntil: Date?
    /// Commits still needed today.
    public var commitsLeft: Int?

    public init(deviceId: UUID, pushMode: PushMode, goalMetUntil: Date? = nil, commitsLeft: Int? = nil) {
        self.deviceId = deviceId
        self.pushMode = pushMode
        self.goalMetUntil = goalMetUntil
        self.commitsLeft = commitsLeft
    }
}

/// Every error the Worker answers with.
public enum ErrorCode: String, Codable, CaseIterable, Sendable {
    case invalidRequest
    case appCheckFailed
    case badLinkKey
    case needsReconnect
    case githubTokenInvalid
    case appNotInstalled
    case notFound
    case githubUnreachable
    case rateLimited
    case `internal`
}

public struct ErrorBody: Codable, Equatable, Sendable {
    public var code: ErrorCode
    /// For logs. Never shown to the user.
    public var message: String?
    /// Seconds to wait before trying again.
    public var retryAfter: Int?

    public init(code: ErrorCode, message: String? = nil, retryAfter: Int? = nil) {
        self.code = code
        self.message = message
        self.retryAfter = retryAfter
    }
}
