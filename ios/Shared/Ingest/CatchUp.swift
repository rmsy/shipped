// CatchUp.swift
import Foundation

/// Catches up from the Worker's 7-day log, with this device's link keys, and
/// adds what it missed. One request, small enough for an extension.
///
/// A stub until #99.
public enum CatchUp {
    public static let ticket = 99

    public static func run() async throws {
        throw NotImplemented("CatchUp.run", ticket: ticket)
    }
}
