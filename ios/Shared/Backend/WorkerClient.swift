// WorkerClient.swift
import Foundation

/// The Worker's HTTP client: attaches App Check and link keys to each call,
/// sends the contract's bodies and maps its error body to `WorkerError`.
/// One file per group of calls extends it.
///
/// A stub until #102.
public struct WorkerClient: Sendable {
    public static let ticket = 102

    public let baseURL: URL
    let authorizer: RequestAuthorizer?

    public init(baseURL: URL, authorizer: RequestAuthorizer? = nil) {
        self.baseURL = baseURL
        self.authorizer = authorizer
    }
}

/// A failed call: the Worker's error body, or no answer at all.
public enum WorkerError: Error, Equatable {
    case worker(ErrorBody, status: Int)
    case unreachable
}
