// KeychainItems.swift
import Foundation
import Security

/// Generic password items of one keychain service, in Shipped's shared
/// access group, either synced through iCloud Keychain or kept on this
/// device only. Each item is named by its account string.
struct KeychainItems: Sendable {
    /// Where an item may go.
    enum Reach: Sendable {
        /// Synchronisable: iCloud Keychain carries it to the user's other
        /// devices, end-to-end encrypted. Readable after the first unlock,
        /// so the extensions can use it in the background.
        case synced
        /// This device only: never synced, and not restored to another
        /// device from a backup.
        case thisDevice
    }

    let service: String
    let accessGroup: String?
    let reach: Reach

    /// The attributes an item is added with, apart from its data.
    func addAttributes(account: String) -> [String: Any] {
        var attributes = query(account: account)
        switch reach {
        case .synced:
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        case .thisDevice:
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
        return attributes
    }

    /// Matches the item named `account`, or every item of the service.
    func query(account: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            // A synced item is found only when the query asks for one.
            kSecAttrSynchronizable as String: reach == .synced ? kCFBooleanTrue as Any : kCFBooleanFalse as Any,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    func set(_ data: Data, account: String) throws {
        let status = SecItemUpdate(query(account: account) as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var attributes = addAttributes(account: account)
            attributes[kSecValueData as String] = data
            let added = SecItemAdd(attributes as CFDictionary, nil)
            guard added == errSecSuccess else { throw KeychainStore.KeychainError.unexpectedStatus(added) }
        default:
            throw KeychainStore.KeychainError.unexpectedStatus(status)
        }
    }

    func data(account: String) throws -> Data? {
        try copy(query(account: account), one: true, returning: kSecReturnData) as? Data
    }

    /// The stored item's attributes, as the keychain reports them.
    func storedAttributes(account: String) throws -> [String: Any]? {
        try copy(query(account: account), one: true, returning: kSecReturnAttributes) as? [String: Any]
    }

    /// Every item of the service, by account.
    func all() throws -> [String: Data] {
        var query = query()
        query[kSecReturnData as String] = true
        var found: [String: Data] = [:]
        for item in try copy(query, one: false, returning: kSecReturnAttributes) as? [[String: Any]] ?? [] {
            if let account = item[kSecAttrAccount as String] as? String, let data = item[kSecValueData as String] as? Data {
                found[account] = data
            }
        }
        return found
    }

    /// The names of every item of the service, without reading their data.
    func names() throws -> [String] {
        let items = try copy(query(), one: false, returning: kSecReturnAttributes) as? [[String: Any]] ?? []
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    /// What `SecItemCopyMatching` finds for `query`: one item or all, as
    /// `returning` asks. `nil` when there is none.
    private func copy(_ query: [String: Any], one: Bool, returning: CFString) throws -> CFTypeRef? {
        var query = query
        query[kSecMatchLimit as String] = one ? kSecMatchLimitOne : kSecMatchLimitAll
        query[returning as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result
        case errSecItemNotFound: return nil
        default: throw KeychainStore.KeychainError.unexpectedStatus(status)
        }
    }

    func delete(account: String) throws {
        let status = SecItemDelete(query(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStore.KeychainError.unexpectedStatus(status)
        }
    }
}
