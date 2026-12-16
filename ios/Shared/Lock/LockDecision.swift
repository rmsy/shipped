// LockDecision.swift
import Foundation

/// Should the apps be locked right now? One pure function, run from scratch
/// at every entry point.
///
/// A stub until #98.
public enum LockDecision {
    public static let ticket = 98

    public static func decide(_ input: LockInput) throws -> LockOutcome {
        throw NotImplemented("LockDecision.decide", ticket: ticket)
    }
}
