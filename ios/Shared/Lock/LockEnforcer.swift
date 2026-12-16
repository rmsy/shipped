// LockEnforcer.swift
import Foundation

/// Reads the store, runs `LockDecision` and applies or clears the shield.
/// Every entry point calls `run(_:)`.
///
/// A stub until #98.
public enum LockEnforcer {
    public static let ticket = 98

    /// Why the decision is being run.
    public enum Trigger: String, Sendable {
        case appOpen
        case push
        case backgroundRefresh
        case shieldButton
        case dayEnd
        case passEnd
        case settingsChanged
    }

    @discardableResult
    public static func run(_ trigger: Trigger) throws -> LockOutcome {
        throw NotImplemented("LockEnforcer.run", ticket: ticket)
    }
}
