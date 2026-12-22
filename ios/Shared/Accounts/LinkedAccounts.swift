// LinkedAccounts.swift
import Foundation

/// How connecting and removing change the linked accounts in the synced
/// settings. Pure: the caller writes the settings.
public enum LinkedAccounts {
    /// The accounts linked now: every one not removed.
    public static func linked(_ settings: UserSettings) -> [LinkedAccount] {
        LockDecision.linkedAccounts(settings)
    }

    /// The linked accounts the GitHub App is installed for: the ones that
    /// count as connected (`LockDecision.installedAccounts`).
    public static func installed(_ settings: UserSettings) -> [LinkedAccount] {
        LockDecision.installedAccounts(settings)
    }

    /// `account`'s entry, when it is linked now.
    public static func entry(_ account: GitHubUserID, in settings: UserSettings) -> LinkedAccount? {
        linked(settings).first { $0.id == account }
    }

    /// When `account` was removed, if the settings mark it removed now (and
    /// not linked again since).
    public static func removedAt(_ account: GitHubUserID, in settings: UserSettings) -> Date? {
        settings.accounts.first { $0.id == account }?.removedAt
    }

    /// Records the account a connect answered with, connected by `device`,
    /// and returns its entry. A new account, or one removed before, is
    /// linked from `now` by this device. An account already linked keeps
    /// when and by which device it was linked, and works again: GitHub has
    /// just vouched for it.
    @discardableResult
    public static func connected(_ account: WireAccount, by device: UUID, at now: Date,
                                 in settings: inout UserSettings) -> LinkedAccount {
        guard let index = settings.accounts.firstIndex(where: { $0.id == account.id }) else {
            let entry = LinkedAccount(id: account.id, login: account.login, linkedAt: now,
                                      connectedBy: device, changedAt: now)
            settings.accounts.append(entry)
            return entry
        }
        var entry = settings.accounts[index]
        if entry.removedAt != nil {
            // Linked again after a removal: later than the removal, so the
            // merge keeps it linked (#105).
            entry.linkedAt = now
            entry.removedAt = nil
            entry.connectedBy = device
        }
        entry.login = account.login
        entry.state = .active
        if entry != settings.accounts[index] {
            entry.changedAt = now
            settings.accounts[index] = entry
        }
        return entry
    }

    /// Marks `account` removed at `now`. Its entry stays, so the removal
    /// wins when devices merge, and commits it counted before `now` keep
    /// counting. Returns whether anything changed.
    @discardableResult
    public static func removed(_ account: GitHubUserID, at now: Date, in settings: inout UserSettings) -> Bool {
        guard let index = settings.accounts.firstIndex(where: { $0.id == account && $0.removedAt == nil }) else {
            return false
        }
        settings.accounts[index].removedAt = now
        settings.accounts[index].changedAt = now
        return true
    }
}
