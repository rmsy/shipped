// FilterEvaluator.swift
import Foundation

/// Applies user filter rules to a (org, repo) pair. Case-insensitive.
public enum FilterEvaluator {
    public static func isAllowed(filter: Filter, org: String, repo: String) -> Bool {
        let orgLower = org.lowercased()
        let repoLower = repo.lowercased()
        let excludeOrgs = Set(filter.excludeOrgs.map { $0.lowercased() })
        let excludeRepos = Set(filter.excludeRepos.map { $0.lowercased() })
        let includeOrgs = Set(filter.includeOrgs.map { $0.lowercased() })
        let includeRepos = Set(filter.includeRepos.map { $0.lowercased() })

        // Exclude wins — covers both org- and repo-level blocks.
        if excludeOrgs.contains(orgLower) { return false }
        if excludeRepos.contains(repoLower) { return false }

        // Include lists, if non-empty, are allow-lists for that dimension.
        let orgIncludeActive = !includeOrgs.isEmpty
        let repoIncludeActive = !includeRepos.isEmpty

        switch (orgIncludeActive, repoIncludeActive) {
        case (false, false):
            return true
        case (true, false):
            return includeOrgs.contains(orgLower)
        case (false, true):
            return includeRepos.contains(repoLower)
        case (true, true):
            // Either dimension granting inclusion is sufficient.
            return includeOrgs.contains(orgLower) || includeRepos.contains(repoLower)
        }
    }
}
