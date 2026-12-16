// NotImplemented.swift
import Foundation

/// What a stub throws until the ticket it names fills it in. Wave 0 (#86)
/// left a stub at the final path of every shared module.
public struct NotImplemented: Error, Equatable, CustomStringConvertible {
    /// The GitHub issue that replaces the stub.
    public let ticket: Int
    public let what: String

    public init(_ what: String, ticket: Int) {
        self.what = what
        self.ticket = ticket
    }

    public var description: String { "\(what) is not implemented yet (#\(ticket))" }
}
