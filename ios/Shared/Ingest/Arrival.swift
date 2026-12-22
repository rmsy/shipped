// Arrival.swift
import Foundation

/// Takes in what a push or the Worker's log brought, the same way for both:
/// each commit is added to the days it belongs in, account changes and the
/// "commits didn't count" notice are recorded, all in one store write. It
/// only ever adds, so a check can never lower a count that a push raised.
///
/// The caller decides the lock right after (`LockEnforcer.run`).
enum Arrival {
    /// What arrived.
    struct Contents {
        var commits: [WireCommit] = []
        /// Accounts whose state the Worker reported.
        var accounts: [WireAccount] = []
        /// Accounts whose link key the Worker refused.
        var refused: [GitHubUserID] = []
        var uncounted: UncountedNotice?
        /// A catch-up that got an answer, which saves when it ran and where to
        /// ask from next time (`nil`: all 7 days).
        var isCatchUp = false
        var logAsOf: Date?
        /// The Worker sent this, in a push or its log, so each commit's
        /// times are when GitHub received it: only then can a commit count
        /// on a day that already closed. Off unless the caller says so: the
        /// gap fill's times can be a commit's own date, which anyone can
        /// set.
        var fromWorker = false
    }

    /// Takes in `contents` at `now`. Returns whether anything in the store
    /// changed.
    @discardableResult
    static func take(_ contents: Contents, store: SharedStore, now: Date, timeZone: TimeZone) throws -> Bool {
        try store.write { transaction in
            var changed = false
            var settings = try transaction.read(.settings)

            let refused = Dictionary(contents.refused.map { ($0, LinkedAccount.State.needsReconnect) },
                                     uniquingKeysWith: { first, _ in first })
            if AccountChanges.apply(contents.accounts, refused: refused, to: &settings, at: now) {
                try transaction.write(.settings, settings)
                changed = true
            }
            if try addCommits(contents.commits, fromWorker: contents.fromWorker, transaction, settings: settings,
                              now: now, timeZone: timeZone) {
                changed = true
            }

            if contents.uncounted != nil || contents.isCatchUp {
                try transaction.update(.deviceMarkers) { markers in
                    if let notice = contents.uncounted {
                        markers.uncounted = notice
                        markers.uncountedReceivedAt = now
                        changed = true
                    }
                    // The catch-up's bookkeeping, which is not news.
                    if contents.isCatchUp {
                        markers.logAsOf = contents.logAsOf
                        markers.lastCatchUpAt = now
                    }
                }
            }
            return changed
        }
    }

    /// Files each commit into its days (`DayLedger.filing`) and saves the
    /// days that changed. A day that already closed keeps its close, unless
    /// the Worker received the commits inside it (`fromWorker`): then it is
    /// worked out again with them (`DayProgress.countingLate`). Today's
    /// record notes when the goal was first met, once. A day written by a
    /// newer version of the app is left as it is.
    private static func addCommits(_ commits: [WireCommit], fromWorker: Bool, _ transaction: StoreTransaction,
                                   settings: UserSettings, now: Date, timeZone: TimeZone) throws -> Bool {
        guard !commits.isEmpty else { return false }
        // Every day that could be read; one missing was written by a newer app.
        var stored: [DayKey: DayRecord] = [:]
        let delivered = commits.map(CommitRecord.init(wire:))
        func read(_ day: DayKey) throws -> DayRecord? {
            do {
                return try transaction.read(.day(day))
            } catch SharedStoreError.newerFormat {
                return nil
            }
        }
        let filed = try DayLedger.filing(delivered, dayEnd: settings.dayEnd.value,
                                         timeZone: timeZone) { day -> DayRecord? in
            stored[day] = try read(day)
            return stored[day]
        }
        let today = try DayBoundary.day(containing: now, dayEnd: settings.dayEnd.value, timeZone: timeZone).day

        var changed = false
        for (day, filedRecord) in filed {
            guard let old = stored[day] else { continue }
            var record = filedRecord
            if day == today, record.close == nil, record.goalMetAt == nil {
                record.goalMetAt = try DayProgress.goalMetAt(record, settings: settings, timeZone: timeZone)
            }
            if fromWorker, record.close != nil {
                let dayBefore = try day.adding(days: -1).flatMap(read)?.close
                record = try DayProgress.countingLate(record, delivered: delivered, since: old,
                                                      dayBefore: dayBefore, settings: settings, timeZone: timeZone)
            }
            guard record != old else { continue }
            try transaction.write(.day(day), record)
            changed = true
        }
        return changed
    }
}

/// Account changes the Worker reports, applied to the synced settings.
enum AccountChanges {
    /// Decides the lock after registration or a refresh changed an
    /// account: one installed nowhere counts as not connected. (A push and
    /// the catch-up decide it themselves.)
    static let decideLock: @Sendable (SharedStore) -> Void = { store in
        _ = try? LockEnforcer.run(.settingsChanged, store: store)
    }

    /// Applies `accounts`, and gives every `refused` one the state the
    /// Worker's refusal stands for. Only accounts already linked are changed,
    /// and a removed one stays removed. Returns whether anything changed.
    static func apply(_ accounts: [WireAccount], refused: [GitHubUserID: LinkedAccount.State],
                      to settings: inout UserSettings, at now: Date) -> Bool {
        var changed = false
        for index in settings.accounts.indices where settings.accounts[index].removedAt == nil {
            var account = settings.accounts[index]
            if let reported = accounts.last(where: { $0.id == account.id }) {
                account.login = reported.login
                switch reported.state {
                case .active: account.state = .active
                case .needsReconnect: account.state = .needsReconnect
                case .appNotInstalled: account.state = .appNotInstalled
                case .removed: account.removedAt = now
                }
            } else if let state = refused[account.id] {
                account.state = state
            }
            guard account != settings.accounts[index] else { continue }
            account.changedAt = now
            settings.accounts[index] = account
            changed = true
        }
        return changed
    }
}

extension CommitRecord {
    /// A commit as the push or the log carried it. Its co-authors are kept
    /// exactly as they arrived: `nil` when the sender didn't say.
    init(wire: WireCommit) {
        self.init(id: wire.id, repo: wire.repo, branch: wire.branch, defaultBranch: wire.defaultBranch,
                  accounts: wire.accounts, coAuthors: wire.coAuthors, receivedAt: wire.receivedAt,
                  landedAt: wire.landedAt, weight: wire.weight, isSquash: wire.squash, messageLine: wire.message)
    }
}
