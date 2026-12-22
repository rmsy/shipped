// LinkKeyStore.swift
import Foundation

/// Where this device keeps its link keys. `LinkKeyStore` outside tests.
public protocol LinkKeyStoring: Sendable {
    func key(for account: GitHubUserID) throws -> LinkKey?
    func allKeys() throws -> [GitHubUserID: LinkKey]
    func save(_ key: LinkKey, for account: GitHubUserID) throws
    func delete(for account: GitHubUserID) throws
}

/// Link keys in the keychain, as synchronisable items in the shared access
/// group, so they reach the user's other devices through iCloud Keychain,
/// which Shipped's server can't read, and the extensions can read them.
/// One item per account, named by its numeric ID.
public struct LinkKeyStore: LinkKeyStoring {
    /// Production's keychain service; staging's is named after it
    /// (`BackendEnvironment.keychainService`).
    static let service = "me.isaacmoore.shipped.link-keys"

    let items: KeychainItems

    /// `accessGroup` is `nil` only in tests, which run unsigned.
    public init(environment: BackendEnvironment = .current,
                accessGroup: String? = KeychainItems.sharedAccessGroup) {
        items = KeychainItems(service: environment.keychainService(Self.service), accessGroup: accessGroup,
                              reach: .synced)
    }

    public func key(for account: GitHubUserID) throws -> LinkKey? {
        try items.data(account: String(account)).flatMap(Self.key(from:))
    }

    /// Every key on this device. An item that isn't a key is left out.
    public func allKeys() throws -> [GitHubUserID: LinkKey] {
        var keys: [GitHubUserID: LinkKey] = [:]
        for (name, data) in try items.all() {
            if let account = GitHubUserID(name), let key = Self.key(from: data) {
                keys[account] = key
            }
        }
        return keys
    }

    public func save(_ key: LinkKey, for account: GitHubUserID) throws {
        try items.set(Data(key.rawValue.utf8), account: String(account))
    }

    /// Deletes the key here and, through iCloud Keychain, on the user's
    /// other devices.
    public func delete(for account: GitHubUserID) throws {
        try items.delete(account: String(account))
    }

    private static func key(from data: Data) -> LinkKey? {
        String(data: data, encoding: .utf8).flatMap(LinkKey.init(rawValue:))
    }
}
