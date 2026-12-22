// GitHubTokenStore.swift
import Foundation

/// Where this device keeps its GitHub tokens. `GitHubTokenStore` outside
/// tests.
public protocol GitHubTokenStoring: Sendable {
    /// One account's tokens, for its `TokenManager`.
    func storage(for account: GitHubUserID) -> TokenStorage
    /// The accounts this device holds a token for.
    func accounts() throws -> Set<GitHubUserID>
    func delete(for account: GitHubUserID) throws
    /// The token manager for `account`'s tokens here, which renews them
    /// through `client`'s Worker.
    func manager(for account: GitHubUserID, client: WorkerClient) -> TokenManager
}

/// This device's GitHub tokens, one set per linked account, in the
/// keychain as this-device-only items: never synced, and not restored to
/// another device. A device gets its own by connecting or reauthorizing.
public struct GitHubTokenStore: GitHubTokenStoring {
    public static let service = "me.isaacmoore.shipped.github-tokens"

    let items: KeychainItems

    /// `accessGroup` is `nil` only in tests, which run unsigned.
    public init(accessGroup: String? = KeychainItems.sharedAccessGroup) {
        items = KeychainItems(service: Self.service, accessGroup: accessGroup, reach: .thisDevice)
    }

    public func storage(for account: GitHubUserID) -> TokenStorage {
        AccountTokenStorage(items: items, account: account)
    }

    /// The accounts with an access token here.
    public func accounts() throws -> Set<GitHubUserID> {
        Set(try items.names().compactMap(AccountTokenStorage.account(holdingAccess:)))
    }

    /// Deletes every token item of `account`.
    public func delete(for account: GitHubUserID) throws {
        let prefix = AccountTokenStorage.item(account, "")
        for name in try items.names() where name.hasPrefix(prefix) {
            try items.delete(account: name)
        }
    }

    /// The same manager each time for one account and Worker, in this
    /// process: it is what keeps two callers from renewing at once.
    public func manager(for account: GitHubUserID, client: WorkerClient) -> TokenManager {
        let key = ManagerKey(service: items.service, accessGroup: items.accessGroup, account: account,
                             worker: client.baseURL)
        return Self.managers.withLock { managers in
            if let manager = managers[key] { return manager }
            let manager = TokenManager(storage: storage(for: account), workerBaseURL: client.baseURL,
                                       authorizer: client.authorizer)
            managers[key] = manager
            return manager
        }
    }

    private struct ManagerKey: Hashable {
        let service: String
        let accessGroup: String?
        let account: GitHubUserID
        let worker: URL
    }

    private static let managers = Locked<[ManagerKey: TokenManager]>([:])
}

/// One account's slice of the token items: `TokenManager`'s names, each
/// prefixed with the account's ID.
struct AccountTokenStorage: TokenStorage {
    let items: KeychainItems
    let account: GitHubUserID

    static func item(_ account: GitHubUserID, _ name: String) -> String { "\(account)/\(name)" }

    /// The account an access token item belongs to, or `nil` for any other
    /// item.
    static func account(holdingAccess item: String) -> GitHubUserID? {
        let suffix = "/" + TokenManager.accessAccount
        guard item.hasSuffix(suffix) else { return nil }
        return GitHubUserID(item.dropLast(suffix.count))
    }

    func setString(_ value: String, account name: String) throws {
        try items.set(Data(value.utf8), account: Self.item(account, name))
    }

    func getString(account name: String) throws -> String? {
        try items.data(account: Self.item(account, name)).flatMap { String(data: $0, encoding: .utf8) }
    }

    func delete(account name: String) throws {
        try items.delete(account: Self.item(account, name))
    }
}

extension GitHubTokenStoring {
    /// A new manager each time, for a store in a test.
    public func manager(for account: GitHubUserID, client: WorkerClient) -> TokenManager {
        TokenManager(storage: storage(for: account), workerBaseURL: client.baseURL, authorizer: client.authorizer)
    }
}
