// DayLedger.swift
import Foundation

/// Adds commit records to a day: a union by commit ID that keeps the higher
/// weight and the earliest of each arrival time, and never removes one.
/// Adding a record the day already has changes nothing. Pure.
public enum DayLedger {
    /// `record` with `commits` added. A commit the day already has is merged
    /// with it (see `merged`); its goal, recap and close are left as they
    /// are, so a commit that arrives after the day closed is kept without
    /// changing how the day ended.
    public static func adding(_ commits: [CommitRecord], to record: DayRecord) -> DayRecord {
        var byID: [CommitID: CommitRecord] = [:]
        for commit in record.commits + commits {
            byID[commit.id] = byID[commit.id].map { merged($0, commit) } ?? normalized(commit)
        }
        var result = record
        result.commits = byID.values.sorted { $0.id < $1.id }
        return result
    }

    /// `commits` added to every day they belong in (see `days(for:)`): each
    /// of those days, starting from its stored record from `stored`, or a
    /// new one when it has none. Ingest files each arrival with this. After
    /// the day end or the time zone changes, filing the recent days' own
    /// commits again puts each in the day it now belongs to; nothing is
    /// removed, and a copy left in a day it no longer belongs to doesn't
    /// count there. A commit outside the calendar's years is left out.
    public static func filing(_ commits: [CommitRecord], dayEnd: DayEnd, timeZone: TimeZone,
                              stored: (DayKey) throws -> DayRecord?) rethrows -> [DayKey: DayRecord] {
        var byDay: [DayKey: [CommitRecord]] = [:]
        for commit in commits {
            guard let days = try? days(for: commit, dayEnd: dayEnd, timeZone: timeZone) else { continue }
            for day in days {
                byDay[day, default: []].append(commit)
            }
        }
        var result: [DayKey: DayRecord] = [:]
        for (day, dayCommits) in byDay {
            result[day] = adding(dayCommits, to: try stored(day) ?? DayRecord(day: day))
        }
        return result
    }

    /// `records`' own commits filed again by `dayEnd` and `timeZone`, after
    /// the day end or the zone changed: each commit is added to the days of
    /// `records` it now belongs in. Returns every one of `records`, changed
    /// or not; a commit that now belongs to a day outside them only stays
    /// where it was. Nothing is removed, so a copy left in a day it no
    /// longer belongs to stays there and doesn't count there. Pure.
    public static func refiling(_ records: [DayRecord], dayEnd: DayEnd, timeZone: TimeZone) -> [DayRecord] {
        let byDay = Dictionary(records.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        let filed = filing(records.flatMap(\.commits), dayEnd: dayEnd, timeZone: timeZone) { byDay[$0] }
        return records.map { filed[$0.day] ?? $0 }
    }

    /// Two versions of one commit as one: the earliest of each arrival time,
    /// the higher weight, every account either names, squash if either says
    /// so, and every co-author either names. The repo, branch and default branch are the earlier
    /// arrival's, or on a tie `existing`'s. When the versions are in
    /// different repos (a fork and its upstream), they are the version that
    /// landed on its default branch first, so the commit counts by the
    /// rules of the repo it landed in.
    public static func merged(_ existing: CommitRecord, _ incoming: CommitRecord) -> CommitRecord {
        let incomingFirst: Bool
        if existing.repo.lowercased() == incoming.repo.lowercased() {
            incomingFirst = incoming.receivedAt < existing.receivedAt
        } else {
            let never = Date.distantFuture
            incomingFirst = (incoming.landedAt ?? never, incoming.receivedAt)
                < (existing.landedAt ?? never, existing.receivedAt)
        }
        var result = incomingFirst ? incoming : existing
        result.receivedAt = min(existing.receivedAt, incoming.receivedAt)
        result.landedAt = [existing.landedAt, incoming.landedAt].compactMap { $0 }.min()
        result.weight = max(existing.weight, incoming.weight)
        result.isSquash = existing.isSquash || incoming.isSquash
        result.accounts = Set(existing.accounts + incoming.accounts).sorted()
        result.coAuthors = coAuthors(existing, incoming)
        result.messageLine = existing.messageLine ?? incoming.messageLine
        return result
    }

    /// The days a commit belongs in: the day it was first pushed and the day
    /// it landed on the default branch, the same day when it was pushed
    /// straight there. "Any branch" counts it on the first and "Default
    /// branch only" on the second, so a commit is kept in both.
    public static func days(for commit: CommitRecord, dayEnd: DayEnd, timeZone: TimeZone) throws -> [DayKey] {
        let times = [commit.receivedAt, commit.landedAt].compactMap { $0 }
        let days = try times.map { try DayBoundary.day(containing: $0, dayEnd: dayEnd, timeZone: timeZone).day }
        return Array(Set(days)).sorted()
    }

    /// Every account a version names as a co-author; `nil` when neither
    /// version says. A union, so versions merge the same in any order.
    private static func coAuthors(_ a: CommitRecord, _ b: CommitRecord) -> [GitHubUserID]? {
        guard a.coAuthors != nil || b.coAuthors != nil else { return nil }
        return Set((a.coAuthors ?? []) + (b.coAuthors ?? [])).sorted()
    }

    private static func normalized(_ commit: CommitRecord) -> CommitRecord {
        var result = commit
        result.accounts = Set(commit.accounts).sorted()
        result.coAuthors = commit.coAuthors.map { Set($0).sorted() }
        return result
    }
}
