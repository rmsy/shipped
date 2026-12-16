// PushApplier.swift
import Foundation

/// Applies a push: adds its commits to their days, records any notice and
/// account change, then runs the lock decision.
///
/// A stub until #99.
public enum PushApplier {
    public static let ticket = 99

    /// Whether the push brought anything new, for iOS's fetch result.
    public enum Result: Sendable {
        case newData
        case noData
    }

    public static func apply(userInfo: [AnyHashable: Any]) throws -> Result {
        throw NotImplemented("PushApplier.apply", ticket: ticket)
    }
}
