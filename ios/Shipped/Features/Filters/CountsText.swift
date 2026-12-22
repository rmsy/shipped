// CountsText.swift
import SwiftUI
import SharedKit

/// The words on the What counts screens. Every count has its plural forms in
/// Filters.xcstrings, and dates and times follow the user's locale.
enum CountsText {
    // MARK: What counts

    static var title: Text {
        Text("What counts", tableName: "Filters", comment: "Title of the What counts screen in Settings.")
    }

    /// `today` is `nil` when today doesn't count.
    static func today(_ today: (counted: Int, goal: Int)?) -> Text {
        guard let today else {
            return Text("Changes apply right away.", tableName: "Filters",
                        comment: "What counts: the line under the title on a day that doesn't count.")
        }
        return Text("Changes apply right away. Today is \(today.counted) of \(today.goal) commits.", tableName: "Filters",
                    comment: "What counts: the line under the title, with today's counted commits and the goal, as 'Today is 3 of 5 commits.'")
    }

    static var repos: Text {
        Text("Repos", tableName: "Filters", comment: "What counts: the Repos row, that page's title, and the label over an org's repos.")
    }

    /// The Repos row's second line.
    static func reposRow(_ repos: SettingsSummary.Repos) -> Text {
        guard repos.counting > 0 else {
            return Text("None count", tableName: "Filters", comment: "What counts: the Repos row's second line when every repo is off.")
        }
        return Text("\(repos.counting) of \(repos.listed) count", tableName: "Filters",
                    comment: "What counts: the Repos row's second line, how many of the listed repos count, as '12 of 14 count'.")
    }

    static var branches: Text {
        Text("Branches", tableName: "Filters", comment: "What counts: the Branches row, and the label over a repo's own rule.")
    }

    /// The Branches row's second line: the rule, and how many repos have
    /// their own.
    static func branchesRow(_ rule: BranchRule, ownRules: Int) -> Text {
        guard ownRules > 0 else { return self.rule(rule) }
        switch rule {
        case .defaultBranchOnly:
            return Text("Default branch only. \(ownRules) repos have their own rule.", tableName: "Filters",
                        comment: "What counts: the Branches row's second line, the rule and how many repos differ from it.")
        case .anyBranch:
            return Text("Any branch. \(ownRules) repos have their own rule.", tableName: "Filters",
                        comment: "What counts: the Branches row's second line, the rule and how many repos differ from it.")
        }
    }

    static var advanced: Text {
        Text("Advanced", tableName: "Filters", comment: "What counts: the label over the co-authored commits switch.")
    }

    static var coAuthored: Text {
        Text("Co-authored commits", tableName: "Filters",
             comment: "What counts: the switch for whether commits that name the user as a co-author count.")
    }

    static var coAuthoredHelp: Text {
        Text("Commits that name you as a co-author count, including ones a coding agent makes with you.",
             tableName: "Filters", comment: "What counts: under the co-authored commits switch.")
    }

    // MARK: Repos

    static func reposLede(_ repos: SettingsSummary.Repos) -> Text {
        guard repos.counting > 0 else {
            return Text("None count.", tableName: "Filters", comment: "Repos page: the line under the title when every repo is off.")
        }
        return Text("\(repos.counting) of \(repos.listed) count.", tableName: "Filters",
                    comment: "Repos page: the line under the title, how many of the listed repos count, as '12 of 14 count.'")
    }

    /// An org's second line in the list; `nil` when it is on and GitHub
    /// listed no repos for it.
    static func ownerRow(_ owner: CountsOwner) -> Text? {
        if owner.counting == 0, !owner.isOn {
            return Text("Doesn’t count", tableName: "Filters", comment: "Repos page: an org or account none of whose repos count.")
        }
        guard !owner.repos.isEmpty else { return nil }
        if owner.counting == owner.repos.count {
            return Text("All \(owner.repos.count) repos count", tableName: "Filters",
                        comment: "Repos page: an org or account whose every repo counts, as 'All 6 repos count'.")
        }
        return Text("\(owner.counting) of \(owner.repos.count) repos count", tableName: "Filters",
                    comment: "Repos page: how many of an org's or account's repos count, as '6 of 7 repos count'.")
    }

    /// When the list was last read from GitHub: "Updated today at 9:41 AM."
    static func updated(_ date: Date, now: Date, timeZone: TimeZone, locale: Locale) -> Text {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale,
                                                   timeZone: timeZone))
        let days = DayKey(containing: date, in: timeZone).flatMap { day in
            DayKey(containing: now, in: timeZone).map { day.days(to: $0) }
        }
        switch days {
        case 0:
            return Text("Updated today at \(time).", tableName: "Filters",
                        comment: "Repos page: when the list was last read from GitHub, with a time, as 'Updated today at 9:41 AM.'")
        case 1:
            return Text("Updated yesterday at \(time).", tableName: "Filters",
                        comment: "Repos page: when the list was last read from GitHub, with a time, as 'Updated yesterday at 6:12 PM.'")
        default:
            let full = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale,
                                                       timeZone: timeZone))
            return Text("Updated \(full).", tableName: "Filters",
                        comment: "Repos page: when the list was last read from GitHub, with a date and time, as 'Updated Dec 14, 2026 at 6:12 PM.'")
        }
    }

    static var chooseRepos: Text {
        Text("Don’t see a repo? Choose what Shipped can see on GitHub.", tableName: "Filters",
             comment: "Repos page: the link that opens GitHub to choose which repos Shipped can see.")
    }

    static var reauthorize: Text {
        Text("Reauthorize GitHub to update this list.", tableName: "Filters",
             comment: "Repos page: the link that signs in to GitHub again, on a device that can't update the list.")
    }

    static var nothingCountsTitle: Text {
        Text("Nothing counts right now", tableName: "Filters", comment: "Repos page: the note's title when every repo is off.")
    }

    static var nothingCountsMessage: Text {
        Text("No commit will add to your goal until a repo counts again. Until then, your locked apps stay locked.",
             tableName: "Filters", comment: "Repos page: the note when every repo is off.")
    }

    // MARK: One org

    static func ownerLede(_ owner: CountsOwner) -> Text? {
        guard !owner.repos.isEmpty else { return nil }
        if owner.counting == 0 {
            return Text("None of its \(owner.repos.count) repos count.", tableName: "Filters",
                        comment: "An org's or account's page: the line under its name when none of its repos count.")
        }
        if owner.counting == owner.repos.count {
            return Text("All \(owner.repos.count) repos count.", tableName: "Filters",
                        comment: "An org's or account's page: the line under its name when every repo counts.")
        }
        return Text("\(owner.counting) of \(owner.repos.count) repos count.", tableName: "Filters",
                    comment: "An org's or account's page: the line under its name, as '6 of 7 repos count.'")
    }

    static func ownerSwitch(_ login: String) -> Text {
        Text("Count commits in \(login)", tableName: "Filters",
             comment: "An org's or account's page: the switch for all its repos. The placeholder is its GitHub name.")
    }

    static func laterRepos(_ count: Bool) -> Text {
        count
            ? Text("Repos added later count too.", tableName: "Filters",
                   comment: "An org's or account's page: under its switch, when it is on.")
            : Text("Repos added later don’t count.", tableName: "Filters",
                   comment: "An org's or account's page: under its switch, when it is off.")
    }

    static func shippedToday(_ count: Int) -> Text {
        Text("\(count) today", tableName: "Filters",
             comment: "An org's or account's page: beside a repo, how many commits it got today, as '2 today'.")
    }

    // MARK: Branches

    static var branchesTitle: Text {
        Text("Which branches count?", tableName: "Filters", comment: "Branches page: the headline.")
    }

    static var branchesLede: Text {
        Text("One rule for every repo.", tableName: "Filters", comment: "Branches page: the line under the headline.")
    }

    static func rule(_ rule: BranchRule) -> Text {
        switch rule {
        case .defaultBranchOnly:
            return Text("Default branch only", tableName: "Filters",
                        comment: "The branch rule that counts a commit once it is on the repo's default branch.")
        case .anyBranch:
            return Text("Any branch", tableName: "Filters", comment: "The branch rule that counts a commit pushed to any branch.")
        }
    }

    static func ruleHelp(_ rule: BranchRule) -> Text {
        switch rule {
        case .defaultBranchOnly:
            return Text("Only merged code counts", tableName: "Filters", comment: "Branches: under 'Default branch only'.")
        case .anyBranch:
            return Text("Includes PRs in progress", tableName: "Filters", comment: "Branches: under 'Any branch'.")
        }
    }

    static var ownRules: Text {
        Text("Repos with their own rule", tableName: "Filters", comment: "Branches page: the label over the repos that differ from the rule.")
    }

    static var addRepo: Text {
        Text("Add a repo", tableName: "Filters", comment: "Branches page: the button that picks a repo to give its own rule.")
    }

    static var done: Text {
        Text("Done", tableName: "Filters", comment: "Branches: the button that closes the page.")
    }

    static var pickRepo: Text {
        Text("Pick a repo", tableName: "Filters", comment: "Title of the list that picks a repo to give its own branch rule.")
    }

    static var search: Text {
        Text("Search", tableName: "Filters", comment: "Pick a repo: the search field.")
    }

    static var clearSearch: Text {
        Text("Clear search", tableName: "Filters", comment: "Pick a repo: VoiceOver label for the button that empties the search field.")
    }

    static var noMatch: Text {
        Text("No repos match.", tableName: "Filters", comment: "Pick a repo: when the search finds nothing.")
    }

    static func inOwner(_ login: String) -> Text {
        Text("In \(login).", tableName: "Filters",
             comment: "A repo's own branch rule: the line under the repo's name. The placeholder is its org or account.")
    }

    static var sameRule: Text {
        Text("Use the same rule as other repos", tableName: "Filters",
             comment: "A repo's own branch rule: the button that takes its own rule away.")
    }

    // MARK: A change that locks apps again

    static var lockTitle: Text {
        Text("Your apps will lock again.", tableName: "Filters",
             comment: "What counts: the title of the sheet shown before a change that locks apps again.")
    }

    static func lockMessage(_ drop: CountsDrop) -> Text {
        if drop.nothingCounts {
            return Text("Today drops to \(drop.counted) of \(drop.goal) commits. No commit will add to your goal until a repo counts again.",
                        tableName: "Filters",
                        comment: "Before a change that locks apps again and leaves no repo counting: today's count after it, and the goal.")
        }
        return Text("Today drops to \(drop.counted) of \(drop.goal) commits. Ship \(drop.goal - drop.counted) more to unlock.",
                    tableName: "Filters",
                    comment: "Before a change that locks apps again: today's count after it, the goal, and how many more commits unlock.")
    }

    /// The button that goes ahead, naming the change.
    static func confirm(_ change: CountsChange) -> Text {
        switch change {
        case .owner(let login, _): return stopCounting(login)
        case .repo(let fullName, _): return stopCounting(RepoName(fullName).name)
        case .coAuthored:
            return Text("Stop counting co-authored commits", tableName: "Filters",
                        comment: "Before a change that locks apps again: the button that turns co-authored commits off.")
        case .branchRule(.defaultBranchOnly), .repoRule(_, .defaultBranchOnly?):
            return Text("Count the default branch only", tableName: "Filters",
                        comment: "Before a change that locks apps again: the button that changes the branch rule to the default branch only.")
        case .branchRule(.anyBranch), .repoRule(_, .anyBranch?):
            return Text("Count any branch", tableName: "Filters",
                        comment: "Before a change that locks apps again: the button that changes the branch rule to any branch.")
        case .repoRule(_, nil): return sameRule
        }
    }

    private static func stopCounting(_ name: String) -> Text {
        Text("Stop counting \(name)", tableName: "Filters",
             comment: "Before a change that locks apps again: the button that turns a repo or an org off. The placeholder is its name.")
    }

    static var cancel: Text {
        Text("Cancel", tableName: "Filters", comment: "Before a change that locks apps again: the button that changes nothing.")
    }

    static var saveFailed: Text {
        Text("Couldn’t save. Try again.", tableName: "Filters", comment: "What counts: when saving a change failed.")
    }
}
