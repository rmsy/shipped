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

// Sending, shared by the calls #99 owns. #102 may move it beside
// `WorkerClient` when it fills in the others.
extension WorkerClient {
    /// How long the log and device state calls wait for an answer. A push
    /// gives the app about 30 seconds in all, and it may make both.
    static let ingestTimeout: TimeInterval = 10

    /// Sends `request` with App Check and returns the body of a 2xx answer.
    /// Any other answer throws `WorkerError.worker`, with the Worker's error
    /// body (or `internal` when it sent none); no answer throws
    /// `.unreachable`.
    func send(_ request: URLRequest) async throws -> Data {
        var request = request
        await authorizer?(&request)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw WorkerError.unreachable
        }
        return try Self.answer(data, response)
    }

    /// The body of a 2xx answer, or the error it carries.
    static func answer(_ data: Data, _ response: URLResponse) throws -> Data {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw WorkerError.unreachable }
        guard !(200..<300).contains(status) else { return data }
        let body = (try? ContractCoding.decoder().decode(ErrorBody.self, from: data)) ?? ErrorBody(code: .internal)
        throw WorkerError.worker(body, status: status)
    }
}

extension URLRequest {
    /// Puts the link keys in their header, separated by commas. They never
    /// go in the URL.
    mutating func setLinkKeys(_ keys: [LinkKey]) {
        setValue(keys.map(\.rawValue).joined(separator: ","), forHTTPHeaderField: LogResponse.linkKeysHeader)
    }
}
