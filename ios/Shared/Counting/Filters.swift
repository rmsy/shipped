// Filters.swift
import Foundation

/// The user's rules for what counts: linked accounts, co-authored commits,
/// the org and repo switches, and the branch rule with each repo's own.
/// Pure.
public enum Filters {
    /// Whether a repo's commits count. The repo's own setting wins; a repo
    /// with none follows its org's or account's switch; an owner with no
    /// switch counts. Repos compare case-insensitively.
    public static func includes(repo: String, settings: UserSettings) -> Bool {
        let key = repo.lowercased()
        if let own = settings.repoSwitches[key]?.value {
            return own
        }
        return settings.ownerSwitches[owner(of: key)]?.value ?? true
    }

    /// The branch rule for a repo: its own, else the global rule.
    public static func branchRule(for repo: String, settings: UserSettings) -> BranchRule {
        settings.repoBranchRules[repo.lowercased()]?.value ?? settings.branchRule.value
    }

    /// The accounts a commit counts for under the co-authored setting: all
    /// of them when it's on; when it's off, only those that authored it. A
    /// commit that doesn't say who co-authored it counts for all of them.
    public static func accounts(of commit: CommitRecord, settings: UserSettings) -> [GitHubUserID] {
        guard !settings.coAuthored.value, let coAuthors = commit.coAuthors else { return commit.accounts }
        return commit.accounts.filter { !coAuthors.contains($0) }
    }

    /// Whether any of `accounts` was linked, and not yet removed, at `time`.
    /// An account that needs reconnecting is still linked.
    public static func isLinked(_ accounts: [GitHubUserID], at time: Date, settings: UserSettings) -> Bool {
        settings.accounts.contains { account in
            guard accounts.contains(account.id) else { return false }
            guard let removedAt = account.removedAt else { return true }
            return time < removedAt
        }
    }

    /// "owner" for "owner/name".
    private static func owner(of repo: String) -> String {
        String(repo.prefix { $0 != "/" })
    }
}
