// PassRules.swift
import Foundation

/// The emergency pass: one a week, from Monday at the day end, for one hour.
public enum PassAvailability: Equatable, Sendable {
    case available
    case running(until: Date)
    case used(nextAt: Date)
}

/// The pass's rules. Pure: the clock and zone are passed in.
///
/// A stub until #101.
public enum PassRules {
    public static let ticket = 101

    public static func availability(uses: [PassUse], now: Date, dayEnd: DayEnd,
                                    timeZone: TimeZone) throws -> PassAvailability {
        throw NotImplemented("PassRules.availability", ticket: ticket)
    }
}
