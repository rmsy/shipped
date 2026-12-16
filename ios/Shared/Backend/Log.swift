// Log.swift
import Foundation

/// Read the Worker's 7-day log. A stub until #99.
extension WorkerClient {
    public func log(since: Date?, linkKeys: [LinkKey]) async throws -> LogResponse {
        throw NotImplemented("WorkerClient.log", ticket: 99)
    }
}
