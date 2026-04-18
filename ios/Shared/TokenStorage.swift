// TokenStorage.swift
import Foundation

/// Abstracts the backing store used by `TokenManager` so tests can
/// substitute an in-memory double for the real keychain.
public protocol TokenStorage: Sendable {
    func setString(_ value: String, account: String) throws
    func getString(account: String) throws -> String?
    func delete(account: String) throws
}

extension KeychainStore: TokenStorage {}

/// Thread-safe in-memory token storage — intended for unit tests.
public final class InMemoryTokenStorage: TokenStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: [String: String] = [:]

    public init() {}

    public func setString(_ value: String, account: String) throws {
        lock.lock(); defer { lock.unlock() }
        data[account] = value
    }

    public func getString(account: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return data[account]
    }

    public func delete(account: String) throws {
        lock.lock(); defer { lock.unlock() }
        data.removeValue(forKey: account)
    }
}
