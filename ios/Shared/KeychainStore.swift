// KeychainStore.swift
import Foundation
import Security

/// Minimal keychain wrapper for storing the GitHub OAuth token.
///
/// We use `kSecAttrAccessGroup` set to the team-prefixed keychain group
/// `<teamID>.me.isaacmoore.shipped` (also declared in each target's
/// `keychain-access-groups` entitlement) so the main app, the ShieldAction
/// extension, and the NotificationService extension can all read the token.
public struct KeychainStore: Sendable {
    /// Fully-qualified keychain access group — must match the
    /// `keychain-access-groups` entitlement value byte-for-byte. iOS does
    /// *not* auto-prepend the team prefix for data-protection keychain items
    /// on current iOS; the literal entitlement string wins.
    public static let defaultAccessGroup = "N6KVBQWA3D.me.isaacmoore.shipped"
    public static let defaultService = "me.isaacmoore.shipped.github"
    public static let githubTokenAccount = "github.oauth.token"

    public let service: String
    public let accessGroup: String?

    public init(service: String = KeychainStore.defaultService,
                accessGroup: String? = KeychainStore.defaultAccessGroup) {
        self.service = service
        self.accessGroup = accessGroup
    }

    public enum KeychainError: Error, Equatable {
        case unexpectedStatus(OSStatus)
        case invalidData
    }

    public func setString(_ value: String, account: String) throws {
        guard let data = value.data(using: .utf8) else { throw KeychainError.invalidData }
        try setData(data, account: account)
    }

    public func getString(account: String) throws -> String? {
        guard let data = try getData(account: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setData(_ data: Data, account: String) throws {
        var query = baseQuery(account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            query.merge(attributes) { _, new in new }
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
        default:
            throw KeychainError.unexpectedStatus(updateStatus)
        }
    }

    public func getData(account: String) throws -> Data? {
        var query = baseQuery(account: account)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            return item as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func delete(account: String) throws {
        let query = baseQuery(account: account)
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    // MARK: - Conveniences for the GitHub token.

    public func setGitHubToken(_ token: String) throws {
        try setString(token, account: Self.githubTokenAccount)
    }

    public func getGitHubToken() throws -> String? {
        try getString(account: Self.githubTokenAccount)
    }

    public func deleteGitHubToken() throws {
        try delete(account: Self.githubTokenAccount)
    }

    // MARK: - Internal

    private func baseQuery(account: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup {
            q[kSecAttrAccessGroup as String] = accessGroup
        }
        return q
    }
}
