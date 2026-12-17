// Devices.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Register and unregister this device.
extension WorkerClient {
    /// Replaces this device's links with the accounts of `request.linkKeys`
    /// and answers for each key, in order.
    public func register(_ request: RegisterRequest) async throws -> RegisterResponse {
        let data = try await send(try self.request("POST", "device/register", body: request))
        return try ContractCoding.decoder().decode(RegisterResponse.self, from: data)
    }

    /// Forgets the device with this push token.
    public func unregister(pushToken: String) async throws {
        _ = try await send(request("DELETE", "device/\(pushToken)"))
    }
}
