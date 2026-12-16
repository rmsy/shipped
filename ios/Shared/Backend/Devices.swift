// Devices.swift
import Foundation

/// Register and unregister this device. A stub until #102.
extension WorkerClient {
    public func register(_ request: RegisterRequest) async throws -> RegisterResponse {
        throw NotImplemented("WorkerClient.register", ticket: 102)
    }

    public func unregister(pushToken: String) async throws {
        throw NotImplemented("WorkerClient.unregister", ticket: 102)
    }
}
