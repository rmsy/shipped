// Accounts.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Connect, refresh and remove a linked account.
extension WorkerClient {
    /// Links the account `request.githubToken` belongs to and returns it,
    /// with a new link key unless one of `linkKeys` (keys this device holds,
    /// at most the contract's 10) is already the account's.
    /// Connecting an account again never cuts off its other keys. Throws
    /// `appNotInstalled` when the token reaches no installation of the
    /// Shipped GitHub App.
    public func connect(_ request: ConnectRequest, linkKeys: [LinkKey] = []) async throws -> ConnectResponse {
        let data = try await send(try self.request("POST", "accounts/connect", body: request,
                                                   linkKeys: linkKeys))
        return try ContractCoding.decoder().decode(ConnectResponse.self, from: data)
    }

    /// Checks a fresh token for `account` with GitHub, so a renamed
    /// account or a new installation is picked up. A token for another
    /// account throws `githubTokenInvalid`.
    public func refresh(account: GitHubUserID, _ request: RefreshRequest,
                        linkKey: LinkKey) async throws -> RefreshResponse {
        let data = try await send(try self.request("POST", "accounts/\(account)/refresh", body: request,
                                                   linkKeys: [linkKey]))
        return try ContractCoding.decoder().decode(RefreshResponse.self, from: data)
    }

    /// Removes `account` from the Worker: every key, link and log row.
    /// Pass `removedAt` to finish a removal made earlier: throws `conflict`,
    /// removing nothing, if the account was connected after it.
    public func remove(account: GitHubUserID, linkKey: LinkKey, removedAt: Date? = nil) async throws {
        var request = request("DELETE", "accounts/\(account)", linkKeys: [linkKey])
        if let removedAt {
            let seconds = String(Int(removedAt.timeIntervalSince1970))
            request.url?.append(queryItems: [URLQueryItem(name: "removedAt", value: seconds)])
        }
        _ = try await send(request)
    }
}
