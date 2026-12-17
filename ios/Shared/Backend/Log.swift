// Log.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Read the Worker's 7-day log: one small GET, so the shield's button can
/// call it from an extension.
extension WorkerClient {
    /// The commits written or changed since `since` (all 7 days without
    /// it), for the accounts of `linkKeys`, and which of those keys were
    /// valid. Throws `WorkerError.unreachable` when there is no answer.
    public func log(since: Date?, linkKeys: [LinkKey]) async throws -> LogResponse {
        let data = try await send(logRequest(since: since, linkKeys: linkKeys))
        return try ContractCoding.decoder().decode(LogResponse.self, from: data)
    }

    func logRequest(since: Date?, linkKeys: [LinkKey]) -> URLRequest {
        var url = baseURL.appendingPathComponent("log")
        if let since {
            url.append(queryItems: [URLQueryItem(name: "since", value: String(Int(since.timeIntervalSince1970)))])
        }
        var request = URLRequest(url: url, timeoutInterval: Self.ingestTimeout)
        request.httpMethod = "GET"
        request.setLinkKeys(linkKeys)
        return request
    }
}

extension WorkerClient {
    /// How long the log and device state calls wait for an answer. A push
    /// gives the app about 30 seconds in all, and it may make both.
    static let ingestTimeout: TimeInterval = 10
}
