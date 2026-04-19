// DailyProgress.swift
import Foundation

/// Per-day counters. `date` is the reset-time boundary instant that started
/// the current day — the value returned by
/// `GitHubClient.mostRecentResetBoundary(now:resetMinutesPastMidnight:timezone:)`
/// at the moment of reset. Two progress records are on the same day iff their
/// `date` fields are equal.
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

    /// Zero counters and clear `unlockedAt`, anchoring `date` to the reset
    /// boundary that started the new day.
    public mutating func reset(at boundary: Date) {
        date = boundary
        commits = 0
        prsClosed = 0
        issuesClosed = 0
        unlockedAt = nil
    }

    public static let zero = DailyProgress()
}
