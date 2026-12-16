// LinkKeyStore.swift
import Foundation

/// Link keys in the keychain, as synchronisable items in the shared access
/// group, so they reach the user's other devices through iCloud Keychain.
///
/// A stub until #102.
public struct LinkKeyStore: Sendable {
    public static let ticket = 102

    public init() {}

    public func key(for account: GitHubUserID) throws -> LinkKey? {
        throw NotImplemented("LinkKeyStore.key(for:)", ticket: Self.ticket)
    }

    public func allKeys() throws -> [GitHubUserID: LinkKey] {
        throw NotImplemented("LinkKeyStore.allKeys", ticket: Self.ticket)
    }

    public func save(_ key: LinkKey, for account: GitHubUserID) throws {
        throw NotImplemented("LinkKeyStore.save", ticket: Self.ticket)
    }

    public func delete(for account: GitHubUserID) throws {
        throw NotImplemented("LinkKeyStore.delete", ticket: Self.ticket)
    }
}
