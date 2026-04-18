// EventDescriptor.swift
import Foundation

/// Mirror of the compact `ev` payload the Worker packs into a silent push.
/// The Worker strives to keep this ≤1 KB.
public struct EventDescriptor: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case push
        case prClosed = "pr_closed"
        case issueClosed = "issue_closed"
    }

    /// `X-GitHub-Delivery` UUID — used as the local dedup key.
    public var id: String
    public var kind: Kind
    /// Owner login (org or user).
    public var org: String
    /// "owner/name".
    public var repo: String
    /// Person who triggered the webhook delivery (e.g. pusher, PR closer).
    public var actor: String
    /// Author of the content (commit author, PR author).
    public var author: String
    /// Only meaningful for `prClosed`. `true` if the PR was merged.
    public var merged: Bool?
    /// How many items this event contributes to the relevant counter
    /// (e.g. number of commits in a push authored by the device's user).
    public var delta: Int
    /// ISO-8601 timestamp from the Worker.
    public var at: Date

    public init(id: String,
                kind: Kind,
                org: String,
                repo: String,
                actor: String,
                author: String,
                merged: Bool? = nil,
                delta: Int,
                at: Date) {
        self.id = id
        self.kind = kind
        self.org = org
        self.repo = repo
        self.actor = actor
        self.author = author
        self.merged = merged
        self.delta = delta
        self.at = at
    }

    /// Extracts an `EventDescriptor` from a silent-push `userInfo` payload's
    /// `ev` key. Returns `nil` if the key is missing or the JSON doesn't match
    /// the wire shape. Shared between `AppDelegate` and `NotificationService`.
    public static func decode(fromUserInfo userInfo: [AnyHashable: Any]) -> EventDescriptor? {
        guard let ev = userInfo["ev"],
              let data = try? JSONSerialization.data(withJSONObject: ev) else {
            return nil
        }
        return try? Self.pushDecoder.decode(EventDescriptor.self, from: data)
    }

    private static let pushDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
