// AccountsList.swift
import Foundation
import SharedKit

/// One linked account as GitHub accounts shows it: its username, and either
/// what it shipped today or that it needs fixing.
struct AccountRow: Equatable, Identifiable {
    enum Status: Equatable {
        /// Working: the commits it counted today, `nil` while today's count
        /// can't be worked out.
        case shipped(Int?)
        /// GitHub stopped answering for it (`needsReconnect`): Reconnect
        /// runs the connect step again.
        case reconnect
        /// Its key was refused here or hasn't arrived on this device:
        /// Reauthorize runs only the sign-in, on this device.
        case reauthorize
    }

    let id: GitHubUserID
    let login: String
    let status: Status
}

/// What GitHub accounts lists. Pure: the caller passes the settings, today's
/// record and the accounts this device can reauthorize.
enum AccountsList {
    /// Every linked account, in the order they were linked. One that needs
    /// reconnecting shows that first, since reauthorizing can't fix it.
    static func rows(settings: UserSettings, today: DayRecord?, timeZone: TimeZone,
                     reauthorize: [GitHubUserID]) -> [AccountRow] {
        let counted = today.flatMap { try? DayProgress.countedCommits($0, settings: settings, timeZone: timeZone) }
        return LinkedAccounts.linked(settings).map { account in
            let status: AccountRow.Status
            if account.state == .needsReconnect {
                status = .reconnect
            } else if reauthorize.contains(account.id) {
                status = .reauthorize
            } else {
                status = .shipped(counted.map { shippedToday(by: account.id, in: $0, settings: settings) })
            }
            return AccountRow(id: account.id, login: account.login, status: status)
        }
    }

    /// Today's counted commits `account` is one of the accounts of, with the
    /// weight each counts for. A commit two linked accounts share counts in
    /// both rows, and once toward the goal.
    static func shippedToday(by account: GitHubUserID, in counted: [CountedCommit],
                             settings: UserSettings) -> Int {
        counted
            .filter { Filters.accounts(of: $0.commit, settings: settings).contains(account) }
            .reduce(0) { $0 + $1.weight }
    }
}

/// What the user asked GitHub accounts to do.
enum AccountAction: Equatable {
    case add
    case reconnect(GitHubUserID, login: String)
    case reauthorize(GitHubUserID, login: String)
    case remove(GitHubUserID, login: String)

    /// The account it acts on, `nil` for adding.
    var account: GitHubUserID? {
        switch self {
        case .add: return nil
        case .reconnect(let id, _), .reauthorize(let id, _), .remove(let id, _): return id
        }
    }

    /// The username of the account being reconnected or reauthorized, to
    /// name the account to sign in as.
    var signingInAs: String? {
        switch self {
        case .reconnect(_, let login), .reauthorize(_, let login): return login
        case .add, .remove: return nil
        }
    }
}

/// What GitHub accounts says after an action that didn't simply work.
enum AccountsNotice: Equatable {
    /// Adding found the account already linked: nothing changed.
    case alreadyLinked(login: String)
    /// The account reaches no installation of Shipped's GitHub App.
    case appNotInstalled
    case connectFailed(GitHubConnect.Failure, login: String?)
    case removeFailed(login: String)

    /// Whether "Try again" repeats the action. Not for an account already
    /// linked, nor one removed meanwhile.
    var canRetry: Bool {
        switch self {
        case .alreadyLinked, .connectFailed(.notLinked, _): return false
        case .appNotInstalled, .connectFailed, .removeFailed: return true
        }
    }
}

/// What an action's outcome leaves on the screen.
struct AccountsResult: Equatable {
    /// An account just added: the "added" confirmation shows.
    var added: LinkedAccount?
    var notice: AccountsNotice?

    static let nothing = AccountsResult()

    /// After the connect step ran for `action`, with `linkedBefore` the
    /// accounts linked when it started. Only an account that wasn't linked
    /// shows as added: one that was (reconnected or reauthorized, even
    /// through "Add account") shows nothing more, since its row changes.
    static func after(_ outcome: GitHubConnect.Outcome, for action: AccountAction,
                      linkedBefore: Set<GitHubUserID>) -> AccountsResult {
        switch outcome {
        case .connected(let entry):
            return linkedBefore.contains(entry.id) ? .nothing : AccountsResult(added: entry)
        case .alreadyLinked(let entry):
            return entry.id == action.account ? .nothing : AccountsResult(notice: .alreadyLinked(login: entry.login))
        case .cancelled:
            return .nothing
        case .appNotInstalled:
            return AccountsResult(notice: .appNotInstalled)
        case .failed(let failure):
            return AccountsResult(notice: .connectFailed(failure, login: action.signingInAs))
        }
    }

    /// After removing `login`'s account.
    static func after(_ outcome: AccountRemoval.Outcome, removing login: String) -> AccountsResult {
        switch outcome {
        case .removed: return .nothing
        case .failed, .keychainUnavailable, .notSaved: return AccountsResult(notice: .removeFailed(login: login))
        }
    }
}
