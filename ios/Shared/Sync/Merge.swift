// Merge.swift
import Foundation

/// How two devices' versions of the synced data merge. Pure, and the same in
/// either order, so every device ends with the same result whichever
/// version it held:
///
/// - a day is a union of commit IDs that never lowers a count, keeps the
///   earliest "met" and "recap seen" times, and never changes how the day
///   ended because of the commits it adds; of two closes, the one counted
///   by the later-changed day end wins;
/// - each setting takes its most recent change, by the time it was changed;
/// - a linked account removed on one device stays removed;
/// - pass uses in the same week are one use;
/// - dismissals and markers keep the earliest time they were set.
public enum Merge {
    /// Two versions of different days.
    public struct DifferentDays: Error, Equatable, Sendable {
        public let local: DayKey
        public let remote: DayKey
    }

    // MARK: Days

    /// Two versions of one day as one. Its commits are the union of both
    /// (see `DayLedger.merged`), so a merge never drops a commit or lowers a
    /// weight. How the day ended (`close`) is never changed by commits a
    /// merge adds: a closed, missed day stays missed. Every part is picked
    /// the same way whichever version is local, so two devices never send a
    /// day back and forth.
    public static func days(_ local: DayRecord, _ remote: DayRecord) throws -> DayRecord {
        guard local.day == remote.day else { throw DifferentDays(local: local.day, remote: remote.day) }
        // Fields a newer version added come from the version that has some.
        let (base, other): (DayRecord, DayRecord)
        if local.unknown.isEmpty != remote.unknown.isEmpty {
            (base, other) = local.unknown.isEmpty ? (remote, local) : (local, remote)
        } else {
            (base, other) = tieBreak(local, remote) == local ? (local, remote) : (remote, local)
        }
        var byID = Dictionary(base.commits.map { ($0.id, $0) }, uniquingKeysWith: commit)
        for version in other.commits {
            byID[version.id] = byID[version.id].map { commit($0, version) } ?? version
        }
        var result = base
        result.commits = byID.values.sorted { $0.id < $1.id }
        result.close = close(local.close, remote.close)
        result.recapSeenAt = earliest(local.recapSeenAt, remote.recapSeenAt)
        // A day that closed unmet has no "met" time (counting clears it), so
        // one device's earlier "met" doesn't contradict the close it keeps.
        // A close worked out again for a later day end brings its own "met"
        // time: the other one was worked out by the day end it replaced.
        if let close = result.close, !close.met {
            result.goalMetAt = nil
        } else if let newer = laterDayEnd(local.close, remote.close) {
            result.goalMetAt = newer == local.close ? local.goalMetAt : remote.goalMetAt
        } else {
            result.goalMetAt = earliest(local.goalMetAt, remote.goalMetAt)
        }
        return result
    }

    /// Two versions of one commit (`DayLedger.merged`), the same in either
    /// order: where the versions tie (same arrival, different message line),
    /// the pick doesn't depend on which is local.
    public static func commit(_ a: CommitRecord, _ b: CommitRecord) -> CommitRecord {
        guard a != b else { return a }
        return tieBreak(DayLedger.merged(a, b), DayLedger.merged(b, a))
    }

    /// How a day ended, when two devices each closed it. A close is never
    /// changed by commits added later (only a moved day end works one out
    /// again: `DayProgress.movingBounds`), so a merge picks one of the two
    /// whole. First the one counted by the later-changed day end
    /// (`DayClose.countedBy`; one without it counts as the earliest): the settings
    /// merge picks the day end by the same stamp, so the close kept is the
    /// one counted by the day end the settings keep, and a device that
    /// hadn't caught up can't bring an older result back. Then a met close,
    /// then a day that didn't count (a day off, or the subscription lapsed:
    /// neither breaks a streak) over a missed one, then the higher count,
    /// then the earlier close.
    public static func close(_ local: DayClose?, _ remote: DayClose?) -> DayClose? {
        guard let local, let remote else { return local ?? remote }
        if let later = laterDayEnd(local, remote) { return later }
        func rank(_ close: DayClose) -> Int { close.met ? 2 : close.kind == .counting ? 0 : 1 }
        if rank(local) != rank(remote) { return rank(local) > rank(remote) ? local : remote }
        if local.counted != remote.counted { return local.counted > remote.counted ? local : remote }
        if local.closedAt != remote.closedAt { return local.closedAt < remote.closedAt ? local : remote }
        return tieBreak(local, remote)
    }

    /// Of two closes, the one counted by the later-changed day end, or `nil`
    /// when they were counted by the same change. A close from before
    /// `countedBy` counts as counted by the earliest, so every device puts
    /// closes in the same order whichever pairs it merges first.
    static func laterDayEnd(_ a: DayClose?, _ b: DayClose?) -> DayClose? {
        guard let a, let b else { return nil }
        let (stampA, stampB) = (a.countedBy?.changedAt ?? .distantPast, b.countedBy?.changedAt ?? .distantPast)
        guard stampA != stampB else { return nil }
        return stampA > stampB ? a : b
    }

    // MARK: Settings

    /// Two versions of the settings as one: each setting takes its most
    /// recent change, and each org or repo entry is a setting of its own.
    /// Linked accounts merge by `accounts(_:_:)`. Fields a newer version
    /// wrote are kept from `local`.
    public static func settings(_ local: UserSettings, _ remote: UserSettings) -> UserSettings {
        var result = local
        result.goal = stamped(local.goal, remote.goal)
        result.dayEnd = stamped(local.dayEnd, remote.dayEnd)
        result.countingDays = stamped(local.countingDays, remote.countingDays)
        result.branchRule = stamped(local.branchRule, remote.branchRule)
        result.repoBranchRules = stampedEntries(local.repoBranchRules, remote.repoBranchRules)
        result.ownerSwitches = stampedEntries(local.ownerSwitches, remote.ownerSwitches)
        result.repoSwitches = stampedEntries(local.repoSwitches, remote.repoSwitches)
        result.coAuthored = stamped(local.coAuthored, remote.coAuthored)
        result.notifications = stamped(local.notifications, remote.notifications)
        result.accounts = accounts(local.accounts, remote.accounts)
        result.uncountedCardOff = stamped(local.uncountedCardOff, remote.uncountedCardOff)
        result.uncountedEmailsDismissed = earliestEntries(local.uncountedEmailsDismissed,
                                                          remote.uncountedEmailsDismissed)
        return result
    }

    /// The more recent change. Two different changes at the same instant
    /// settle the same way on every device.
    public static func stamped<Value>(_ local: Stamped<Value>, _ remote: Stamped<Value>) -> Stamped<Value> {
        if local.changedAt != remote.changedAt { return local.changedAt > remote.changedAt ? local : remote }
        return tieBreak(local, remote)
    }

    /// Per-key settings (an org's switch, a repo's rule): each key takes its
    /// most recent change. A key only one side has is kept.
    public static func stampedEntries<Value>(_ local: [String: Stamped<Value>],
                                             _ remote: [String: Stamped<Value>]) -> [String: Stamped<Value>] {
        local.merging(remote) { stamped($0, $1) }
    }

    // MARK: Accounts

    /// Two lists of linked accounts as one, by GitHub ID.
    public static func accounts(_ local: [LinkedAccount], _ remote: [LinkedAccount]) -> [LinkedAccount] {
        var byID: [GitHubUserID: LinkedAccount] = [:]
        for account in local + remote {
            byID[account.id] = byID[account.id].map { self.account($0, account) } ?? account
        }
        return byID.values.sorted { $0.id < $1.id }
    }

    /// Two versions of one linked account. One removed stays removed, at the
    /// earliest removal, whatever the other device changed without knowing:
    /// only linking it again after the removal brings it back. Otherwise the
    /// most recent change wins.
    public static func account(_ local: LinkedAccount, _ remote: LinkedAccount) -> LinkedAccount {
        switch (local.removedAt, remote.removedAt) {
        case let (removed?, nil):
            return remote.linkedAt > removed ? remote : local
        case let (nil, removed?):
            return local.linkedAt > removed ? local : remote
        case let (localRemoved?, remoteRemoved?) where localRemoved != remoteRemoved:
            return localRemoved < remoteRemoved ? local : remote
        default:
            if local.changedAt != remote.changedAt { return local.changedAt > remote.changedAt ? local : remote }
            return tieBreak(local, remote)
        }
    }

    // MARK: Pass

    /// Two lists of pass uses as one, by the pass's own rule
    /// (`PassRules.merged`): one use per week, the one that started first,
    /// whole, so sync, the lock and the pass screen keep the same use.
    public static func passUses(_ local: [PassUse], _ remote: [PassUse]) -> [PassUse] {
        let all = local + remote
        let byWeek = Dictionary(grouping: all, by: \.week)
        // The rule keeps the first of two uses it can't tell apart (it
        // compares start, end and device, as `PassRules.earlier` does). Two
        // that differ only in fields from a newer version still pick the
        // same one whichever is local (until #358 moves this into the rule).
        return PassRules.merged(all).map { kept in
            (byWeek[kept.week] ?? [])
                .filter { $0.startedAt == kept.startedAt && $0.endsAt == kept.endsAt && $0.usedOn == kept.usedOn }
                .reduce(kept, tieBreak)
        }
    }

    // MARK: Markers and the repo list

    /// Two versions of the synced markers as one. "Streak ended" seen and
    /// "Start fresh" are settings (the latest change wins); a dismissal is
    /// kept at its earliest time; the review prompt at its latest.
    public static func markers(_ local: SyncedMarkers, _ remote: SyncedMarkers) -> SyncedMarkers {
        var result = local
        result.streakEndedSeen = stamped(local.streakEndedSeen, remote.streakEndedSeen)
        result.startFresh = stamped(local.startFresh, remote.startFresh)
        result.lastReviewPromptAt = latest(local.lastReviewPromptAt, remote.lastReviewPromptAt)
        result.dismissedMessages = earliestEntries(local.dismissedMessages, remote.dismissedMessages)
        return result
    }

    /// The repo list GitHub reported last.
    public static func repoCatalog(_ local: RepoCatalog, _ remote: RepoCatalog) -> RepoCatalog {
        let never = Date.distantPast
        let (l, r) = (local.updatedAt ?? never, remote.updatedAt ?? never)
        if l != r { return l > r ? local : remote }
        return tieBreak(local, remote)
    }

    /// Dismissals by key, each at the earliest time any device dismissed it.
    public static func earliestEntries(_ local: [String: Date], _ remote: [String: Date]) -> [String: Date] {
        local.merging(remote) { min($0, $1) }
    }

    // MARK: Helpers

    static func earliest(_ a: Date?, _ b: Date?) -> Date? {
        [a, b].compactMap { $0 }.min()
    }

    static func latest(_ a: Date?, _ b: Date?) -> Date? {
        [a, b].compactMap { $0 }.max()
    }

    /// One of two different values that tie on every rule, picked the same
    /// way whichever is local: the larger by its stored JSON.
    static func tieBreak<Value: Encodable & Equatable>(_ a: Value, _ b: Value) -> Value {
        guard a != b else { return a }
        let encoder = ContractCoding.modelEncoder()
        let (ea, eb) = ((try? encoder.encode(a)) ?? Data(), (try? encoder.encode(b)) ?? Data())
        return ea.lexicographicallyPrecedes(eb) ? b : a
    }
}
