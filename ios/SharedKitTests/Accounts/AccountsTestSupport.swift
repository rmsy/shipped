// AccountsTestSupport.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Link keys kept in memory.
final class FakeLinkKeys: LinkKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [GitHubUserID: LinkKey]

    /// Thrown by every read, as a locked keychain would.
    var readError: Error?

    init(_ keys: [GitHubUserID: LinkKey] = [:]) { self.keys = keys }

    func key(for account: GitHubUserID) throws -> LinkKey? {
        if let readError { throw readError }
        return lock.withLock { keys[account] }
    }
    func allKeys() throws -> [GitHubUserID: LinkKey] {
        if let readError { throw readError }
        return lock.withLock { keys }
    }
    func save(_ key: LinkKey, for account: GitHubUserID) throws { lock.withLock { keys[account] = key } }
    func delete(for account: GitHubUserID) throws { _ = lock.withLock { keys.removeValue(forKey: account) } }
}

/// GitHub tokens kept in memory, one storage per account.
final class FakeTokens: GitHubTokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storages: [GitHubUserID: InMemoryTokenStorage] = [:]

    func storage(for account: GitHubUserID) -> TokenStorage {
        lock.withLock {
            if let storage = storages[account] { return storage }
            let storage = InMemoryTokenStorage()
            storages[account] = storage
            return storage
        }
    }

    func accounts() throws -> Set<GitHubUserID> {
        let all = lock.withLock { storages }
        return Set(all.compactMap { (try? $0.value.getString(account: TokenManager.accessAccount)) != nil ? $0.key : nil })
    }

    func delete(for account: GitHubUserID) throws { _ = lock.withLock { storages.removeValue(forKey: account) } }

    /// Gives `account` an access token.
    func give(_ account: GitHubUserID, token: String = "gho_token") throws {
        try storage(for: account).setString(token, account: TokenManager.accessAccount)
    }
}

/// Records what a fake Worker call was asked and answers as told.
final class Calls<Request>: @unchecked Sendable {
    private let lock = NSLock()
    private var made: [Request] = []

    var requests: [Request] { lock.withLock { made } }

    func record(_ request: Request) { lock.withLock { made.append(request) } }
}

extension XCTestCase {
    /// A Worker client whose transport answers every request with `status`
    /// and `body`, and records the request it was given.
    func workerClient(status: Int = 200, body: String = "{}", sent: Calls<URLRequest>? = nil,
                      authorizer: RequestAuthorizer? = nil) throws -> WorkerClient {
        let base = try XCTUnwrap(URL(string: "https://worker.invalid"))
        return WorkerClient(baseURL: base, authorizer: authorizer, transport: { request in
            sent?.record(request)
            let response = try XCTUnwrap(HTTPURLResponse(url: base, statusCode: status, httpVersion: nil,
                                                         headerFields: nil))
            return (Data(body.utf8), response)
        })
    }
}
