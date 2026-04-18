// Filter.swift
import Foundation

/// Which orgs / repos count toward the goal.
///
/// Semantics:
/// - Empty include lists mean "allow all" for that dimension.
/// - Exclude takes priority over include: a repo matched by both is excluded.
/// - Matching is case-insensitive (GitHub treats logins/repo names as
///   case-insensitive for identity purposes).
public struct Filter: Codable, Sendable, Equatable {
    public var includeOrgs: Set<String>
    public var excludeOrgs: Set<String>
    /// Fully-qualified "owner/name".
    public var includeRepos: Set<String>
    public var excludeRepos: Set<String>

    public init(includeOrgs: Set<String> = [],
                excludeOrgs: Set<String> = [],
                includeRepos: Set<String> = [],
                excludeRepos: Set<String> = []) {
        self.includeOrgs = includeOrgs
        self.excludeOrgs = excludeOrgs
        self.includeRepos = includeRepos
        self.excludeRepos = excludeRepos
    }

    public static let empty = Filter()

    /// Whether an event for the given `org` / `repo` ("owner/name") is allowed.
    public func matches(org: String, repo: String) -> Bool {
        FilterEvaluator.isAllowed(filter: self, org: org, repo: repo)
    }
}
