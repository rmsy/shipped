// DayBoundary.swift
import Foundation

/// A day of Shipped's calendar and when it starts and ends.
public struct DayInterval: Equatable, Sendable {
    public var day: DayKey
    public var start: Date
    public var end: Date

    public init(day: DayKey, start: Date, end: Date) {
        self.day = day
        self.start = start
        self.end = end
    }
}

/// Which day a time belongs to: a day runs from day end to day end, in the
/// time zone passed in. Pure.
///
/// A stub until #95.
public enum DayBoundary {
    public static let ticket = 95

    public static func day(containing time: Date, dayEnd: DayEnd, timeZone: TimeZone) throws -> DayInterval {
        throw NotImplemented("DayBoundary.day(containing:)", ticket: ticket)
    }
}
