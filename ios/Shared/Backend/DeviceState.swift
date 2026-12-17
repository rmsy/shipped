// DeviceState.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Tell the Worker this device's push mode, "goal met until" and commits
/// left. The Worker stores it exactly as sent: a field left out clears it.
extension WorkerClient {
    public func reportState(_ request: DeviceStateRequest, linkKeys: [LinkKey]) async throws {
        _ = try await send(try stateRequest(request, linkKeys: linkKeys))
    }

    func stateRequest(_ state: DeviceStateRequest, linkKeys: [LinkKey]) throws -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent("device/state"),
                                 timeoutInterval: Self.ingestTimeout)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setLinkKeys(linkKeys)
        request.httpBody = try ContractCoding.wireEncoder().encode(state)
        return request
    }
}
