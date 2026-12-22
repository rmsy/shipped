// CountsChange.swift
import Foundation
import SharedKit

/// One change to what counts. A repo's own setting wins over its org's, and
/// a repo with none follows its org (`Filters`), so each change keeps to
/// that: an org's switch takes its repos with it, and a repo turned back to
/// what its org does follows the org again.
enum CountsChange: Equatable {
    /// An org's or account's switch. Repos inside that differed follow it
    /// again; the user can then turn any of them on or off.
    case owner(String, counts: Bool)
    /// One repo, as "owner/name".
    case repo(String, counts: Bool)
    /// The branch rule for every repo without its own.
    case branchRule(BranchRule)
    /// One repo's own branch rule; `nil` takes it away.
    case repoRule(String, BranchRule?)
    case coAuthored(Bool)

    /// Changes `settings`, stamping what it changes with `now`, so the
    /// latest change wins across devices.
    func apply(to settings: inout UserSettings, now: Date) {
        switch self {
        case .owner(let login, let counts):
            let owner = login.lowercased()
            settings.ownerSwitches[owner] = Stamped(counts, changedAt: now)
            for (repo, own) in settings.repoSwitches where own.value != nil && RepoName(repo).owner == owner {
                settings.repoSwitches[repo] = Stamped<Bool?>(nil, changedAt: now)
            }
        case .repo(let fullName, let counts):
            let key = fullName.lowercased()
            let ownerCounts = settings.ownerSwitches[RepoName(key).owner]?.value ?? true
            settings.repoSwitches[key] = Stamped<Bool?>(counts == ownerCounts ? nil : counts, changedAt: now)
        case .branchRule(let rule):
            settings.branchRule = Stamped(rule, changedAt: now)
        case .repoRule(let fullName, let rule):
            settings.repoBranchRules[fullName.lowercased()] = Stamped<BranchRule?>(rule, changedAt: now)
        case .coAuthored(let counts):
            settings.coAuthored = Stamped(counts, changedAt: now)
        }
    }

    /// `settings` with this change made.
    func applied(to settings: UserSettings, now: Date) -> UserSettings {
        var changed = settings
        apply(to: &changed, now: now)
        return changed
    }
}

/// "owner/name", split.
struct RepoName: Equatable {
    let owner: String
    let name: String

    init(_ fullName: String) {
        let parts = fullName.split(separator: "/", maxSplits: 1).map(String.init)
        owner = parts.first ?? fullName
        name = parts.count == 2 ? parts[1] : fullName
    }
}

/// What today becomes when a change locks apps that are open now, for the
/// sheet that asks first.
struct CountsDrop: Equatable {
    /// Today's count after the change, below `goal`.
    var counted: Int
    var goal: Int
    /// No listed repo would count, so shipping more wouldn't unlock.
    var nothingCounts: Bool

    /// The drop `change` causes, or `nil` when it locks nothing that is open
    /// now. Pure: it asks the lock's own decision before and after the
    /// change (`SettingsLockCheck.outcome`), so it says what saving does.
    static func from(_ change: CountsChange, snapshot: AppSnapshot, now: Date, timeZone: TimeZone) -> CountsDrop? {
        let changed = change.applied(to: snapshot.settings, now: now)
        guard let before = SettingsLockCheck.outcome(snapshot.settings, snapshot: snapshot, now: now,
                                                     timeZone: timeZone),
              let after = SettingsLockCheck.outcome(changed, snapshot: snapshot, now: now, timeZone: timeZone),
              !before.isLocked, after.isLocked,
              let today = try? DayBoundary.day(containing: now, dayEnd: changed.dayEnd.value, timeZone: timeZone).day
        else { return nil }
        var record = snapshot.days.last { $0.day == today } ?? DayRecord(day: today)
        // Today is still open whatever its record says, as the lock reads it.
        record.close = nil
        guard let counted = try? DayProgress.counted(record, settings: changed, timeZone: timeZone) else { return nil }
        return CountsDrop(counted: counted, goal: changed.goal.value,
                          nothingCounts: CountsList.nothingCounts(changed, catalog: snapshot.repoCatalog))
    }
}
