// Accounts.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Connect, refresh and remove a linked account.
extension WorkerClient {
    /// Links the account `request.githubToken` belongs to and returns it
    /// with a new link key. Connecting an account again adds a key; the
    /// others keep working. Throws `appNotInstalled` when the token reaches
    /// no installation of the Shipped GitHub App.
    public func connect(_ request: ConnectRequest) async throws -> ConnectResponse {
        let data = try await send(try self.request("POST", "accounts/connect", body: request))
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
    public func remove(account: GitHubUserID, linkKey: LinkKey) async throws {
        _ = try await send(request("DELETE", "accounts/\(account)", linkKeys: [linkKey]))
    }
}
