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

// MARK: - FilterV2 (UI-facing shape)

/// The default action for any repo not listed in `FilterV2.repos`.
public enum DefaultScope: String, Codable, Sendable, CaseIterable {
    /// Count commits from every repo unless explicitly ignored.
    case all
    /// Count commits from public repos only; private repos ignored unless listed.
    case publicOnly
    /// Count nothing unless the repo is in the list with state `.count`.
    case none
}

/// What to do with a specific repo. Overrides the default scope.
public enum RepoState: String, Codable, Sendable, CaseIterable {
    case count
    case ignore
}

public struct RepoRule: Codable, Sendable, Equatable {
    public var name: String
    public var state: RepoState

    public init(name: String, state: RepoState) {
        self.name = name
        self.state = state
    }
}

/// Design-aligned filter shape. Translated to `Filter` for on-disk and
/// evaluation-path use by the `StateMutator`.
///
/// The translation rules:
/// - `.all`  → empty `includeRepos`, and every `.ignore` row → `excludeRepos`.
/// - `.none` → every `.count` row → `includeRepos`, ignores dropped (noise).
/// - `.publicOnly` → cannot be expressed losslessly in `Filter` (no
///   public-vs-private bit). We approximate by treating it like `.all` and
///   deferring the real gate to the reconcile / webhook path, which already
///   has repo visibility. Extra `ignore` rows still become `excludeRepos`.
public struct FilterV2: Codable, Sendable, Equatable {
    public var defaultScope: DefaultScope
    public var repos: [RepoRule]

    public init(defaultScope: DefaultScope = .all, repos: [RepoRule] = []) {
        self.defaultScope = defaultScope
        self.repos = repos
    }

    public static let empty = FilterV2()

    /// Lossy translation to the legacy `Filter` shape that
    /// `FilterEvaluator`/`Reconciler` still consume. See type-level docs for
    /// the per-mode rules.
    public func toLegacy() -> Filter {
        var include: Set<String> = []
        var exclude: Set<String> = []
        for rule in repos {
            switch rule.state {
            case .count: include.insert(rule.name)
            case .ignore: exclude.insert(rule.name)
            }
        }
        switch defaultScope {
        case .all, .publicOnly:
            return Filter(includeRepos: [], excludeRepos: exclude)
        case .none:
            return Filter(includeRepos: include, excludeRepos: exclude)
        }
    }

    /// Best-effort reverse mapping from a legacy `Filter`. Org lists are
    /// dropped (UI no longer surfaces them). If `includeRepos` is empty we
    /// assume `.all`; otherwise `.none` (allowlist mode).
    public static func fromLegacy(_ legacy: Filter) -> FilterV2 {
        var rules: [RepoRule] = []
        for name in legacy.includeRepos.sorted() {
            rules.append(RepoRule(name: name, state: .count))
        }
        for name in legacy.excludeRepos.sorted() {
            rules.append(RepoRule(name: name, state: .ignore))
        }
        let scope: DefaultScope = legacy.includeRepos.isEmpty ? .all : .none
        return FilterV2(defaultScope: scope, repos: rules)
    }
}
