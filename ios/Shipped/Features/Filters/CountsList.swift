// CountsList.swift
import Foundation
import SharedKit

/// An org or account in the synced list, with its repos.
struct CountsOwner: Equatable, Identifiable {
    struct Repo: Equatable, Identifiable {
        /// "owner/name", as GitHub spells it.
        let fullName: String
        let name: String
        /// The full name in lower case, as the settings key it.
        let id: String
        var counts: Bool

        init(fullName: String, counts: Bool) {
            self.fullName = fullName
            self.counts = counts
            name = RepoName(fullName).name
            id = fullName.lowercased()
        }
    }

    var login: String
    /// The org's own switch, which repos added later follow.
    var isOn: Bool
    /// In alphabetical order.
    var repos: [Repo]

    var id: String { login.lowercased() }
    var counting: Int { repos.count(where: \.counts) }
}

/// A repo with a branch rule of its own.
struct RepoRule: Equatable, Identifiable {
    var fullName: String
    var rule: BranchRule

    var id: String { fullName.lowercased() }
}

/// What the What counts screens list, worked out from the synced repo list
/// (`RepoCatalog`) and the settings. Pure.
enum CountsList {
    /// The orgs and accounts, in alphabetical order. One GitHub listed no
    /// repo for is there too, and so is one only a repo names.
    static func owners(_ settings: UserSettings, catalog: RepoCatalog) -> [CountsOwner] {
        var logins: [String: String] = [:]
        var repos: [String: [CountsOwner.Repo]] = [:]
        for repo in catalog.repos {
            let owner = RepoName(repo.fullName).owner
            logins[owner.lowercased()] = owner
            repos[owner.lowercased(), default: []].append(
                .init(fullName: repo.fullName, counts: Filters.includes(repo: repo.fullName, settings: settings))
            )
        }
        for owner in catalog.owners { logins[owner.login.lowercased()] = owner.login }
        return logins.map { key, login in
            CountsOwner(login: login, isOn: isOn(owner: login, settings),
                        repos: (repos[key] ?? []).sorted { alphabetical($0.name, $1.name) })
        }
        .sorted { alphabetical($0.login, $1.login) }
    }

    /// An org's or account's own switch. One with none counts, as in
    /// `Filters.includes`.
    static func isOn(owner login: String, _ settings: UserSettings) -> Bool {
        settings.ownerSwitches[login.lowercased()]?.value ?? true
    }

    /// Whether every listed repo is off. False while nothing is listed yet.
    static func nothingCounts(_ settings: UserSettings, catalog: RepoCatalog) -> Bool {
        SettingsSummary.repos(settings, catalog: catalog)?.counting == 0
    }

    /// The repos with their own branch rule, in alphabetical order, spelled
    /// as the list spells them. One no longer in the list stays, so its rule
    /// can still be taken away.
    static func ownRules(_ settings: UserSettings, catalog: RepoCatalog) -> [RepoRule] {
        let spelling = Dictionary(catalog.repos.map { ($0.fullName.lowercased(), $0.fullName) },
                                  uniquingKeysWith: { first, _ in first })
        return settings.repoBranchRules
            .compactMap { key, own in own.value.map { RepoRule(fullName: spelling[key] ?? key, rule: $0) } }
            .sorted { alphabetical($0.fullName, $1.fullName) }
    }

    /// How many repos have their own branch rule.
    static func ownRuleCount(_ settings: UserSettings) -> Int {
        settings.repoBranchRules.values.count { $0.value != nil }
    }

    /// Today's commits by repo ("owner/name" in lower case), as they count
    /// while the repo does: what turning it off takes away, and turning it
    /// on brings back.
    static func shippedToday(_ record: DayRecord?, settings: UserSettings, timeZone: TimeZone) -> [String: Int] {
        guard let record else { return [:] }
        var everyRepo = settings
        everyRepo.ownerSwitches = [:]
        everyRepo.repoSwitches = [:]
        let commits = (try? DayProgress.countedCommits(record, settings: everyRepo, timeZone: timeZone)) ?? []
        return commits.reduce(into: [:]) { $0[$1.commit.repo.lowercased(), default: 0] += $1.weight }
    }

    /// The owners with only the repos whose "owner/name" holds `search`,
    /// leaving out owners with none. An empty search keeps every repo.
    static func matching(_ search: String, in owners: [CountsOwner]) -> [CountsOwner] {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return owners.compactMap { owner in
            var owner = owner
            if !search.isEmpty {
                owner.repos = owner.repos.filter { $0.fullName.localizedStandardContains(search) }
            }
            return owner.repos.isEmpty ? nil : owner
        }
    }

    private static func alphabetical(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }
}
