// DeviceState.swift
import Foundation

/// Tell the Worker this device's push mode, "goal met until" and commits
/// left. A stub until #99.
extension WorkerClient {
    public func reportState(_ request: DeviceStateRequest, linkKeys: [LinkKey]) async throws {
        throw NotImplemented("WorkerClient.reportState", ticket: 99)
    }
}
