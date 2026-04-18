// Goal.swift
import Foundation

/// How per-metric thresholds compose into a single "goal met" boolean.
public enum Combiner: String, Codable, Sendable, CaseIterable {
    /// Every enabled (non-nil) metric must be met.
    case all
    /// At least one enabled metric must be met.
    case any
}

/// The user's daily contribution target. A `nil` metric means the metric is
/// disabled and skipped from the combiner.
public struct Goal: Codable, Sendable, Equatable {
    public var commits: Int?
    public var prsClosed: Int?
    public var issuesClosed: Int?
    public var combiner: Combiner

    public init(commits: Int? = nil,
                prsClosed: Int? = nil,
                issuesClosed: Int? = nil,
                combiner: Combiner = .all) {
        self.commits = commits
        self.prsClosed = prsClosed
        self.issuesClosed = issuesClosed
        self.combiner = combiner
    }

    /// Default goal used until the user configures their own.
    public static let `default` = Goal(commits: 1, prsClosed: nil, issuesClosed: nil, combiner: .all)
}
