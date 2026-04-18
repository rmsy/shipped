// DailyProgress.swift
import Foundation

/// Per-day counters. `date` is the local-day anchor (start-of-day in the
/// device's current timezone); compare with `isSameLocalDay(as:)` to decide if
/// a new day has begun.
public struct DailyProgress: Codable, Sendable, Equatable {
    public var date: Date
    public var commits: Int
    public var prsClosed: Int
    public var issuesClosed: Int
    public var unlockedAt: Date?

    public init(date: Date = Date(),
                commits: Int = 0,
                prsClosed: Int = 0,
                issuesClosed: Int = 0,
                unlockedAt: Date? = nil) {
        self.date = date
        self.commits = commits
        self.prsClosed = prsClosed
        self.issuesClosed = issuesClosed
        self.unlockedAt = unlockedAt
    }

    /// True when `self.date` and `other` fall on the same local calendar day.
    public func isSameLocalDay(as other: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        calendar.isDate(date, inSameDayAs: other)
    }

    /// Zero counters and clear `unlockedAt`, re-anchoring `date` to the given
    /// instant. Used by the DeviceActivityMonitor extension at day rollover.
    public mutating func reset(to newDate: Date = Date()) {
        date = newDate
        commits = 0
        prsClosed = 0
        issuesClosed = 0
        unlockedAt = nil
    }

    public static let zero = DailyProgress()
}
