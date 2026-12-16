// Accounts.swift
import Foundation

/// Connect, refresh and remove a linked account. A stub until #102.
extension WorkerClient {
    public func connect(_ request: ConnectRequest) async throws -> ConnectResponse {
        throw NotImplemented("WorkerClient.connect", ticket: 102)
    }

    public func refresh(account: GitHubUserID, _ request: RefreshRequest, linkKey: LinkKey) async throws -> RefreshResponse {
        throw NotImplemented("WorkerClient.refresh", ticket: 102)
    }

    public func remove(account: GitHubUserID, linkKey: LinkKey) async throws {
        throw NotImplemented("WorkerClient.remove", ticket: 102)
    }
}
