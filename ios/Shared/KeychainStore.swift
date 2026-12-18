// KeychainStore.swift
import Foundation

/// 0.1's keychain: one signed-in GitHub token pair, under its own service.
/// Nothing reads it now; each linked account has its own tokens
/// (`GitHubTokenStore`). All that's left is deleting it, which
/// `PushRegistration` does at launch. Every keychain call goes through
/// `KeychainItems`.
public struct KeychainStore: Sendable {
    static let service = "me.isaacmoore.shipped.github"

    let items: KeychainItems

    /// `accessGroup` is `nil` only in tests, which run unsigned.
    public init(accessGroup: String? = KeychainItems.sharedAccessGroup) {
        // 0.1 added its items without asking for sync, so they are this
        // device's.
        items = KeychainItems(service: Self.service, accessGroup: accessGroup, reach: .thisDevice)
    }

    /// Deletes every item 0.1 kept, if any are there.
    public func deleteAll() throws {
        try items.deleteAll()
    }
}
