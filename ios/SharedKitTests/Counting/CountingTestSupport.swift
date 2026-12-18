// CountingTestSupport.swift
import XCTest
@testable import SharedKit

/// Builders shared by the counting tests.
enum Counting {
    static let isaac: GitHubUserID = 406_387
    static let work: GitHubUserID = 9_001

    static func zone(_ identifier: String) throws -> TimeZone {
        try XCTUnwrap(TimeZone(identifier: identifier), "no zone \(identifier)")
    }

    static func chicago() throws -> TimeZone { try zone("America/Chicago") }

    static func day(_ raw: String) throws -> DayKey {
        try XCTUnwrap(DayKey(rawValue: raw), "bad day \(raw)")
    }

    /// A time written as "2026-12-16T09:59:00Z".
    static func time(_ iso: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: iso), "bad time \(iso)")
    }

    /// A commit ID made from a small number.
    static func id(_ number: Int) throws -> CommitID {
        let hex = String(number, radix: 16)
        return try XCTUnwrap(CommitID(rawValue: String(repeating: "0", count: 12 - hex.count) + hex))
    }

    static func commit(_ number: Int, repo: String = "rmsy/shipped", branch: String = "main",
                       accounts: [GitHubUserID] = [isaac], coAuthors: [GitHubUserID]? = nil,
                       receivedAt: Date, landedAt: Date?, weight: Int = 1,
                       isSquash: Bool = false) throws -> CommitRecord {
        CommitRecord(id: try id(number), repo: repo, branch: branch, defaultBranch: "main",
                     accounts: accounts, coAuthors: coAuthors, receivedAt: receivedAt, landedAt: landedAt,
                     weight: weight, isSquash: isSquash)
    }

    /// A commit pushed straight to the default branch: both times equal.
    static func direct(_ number: Int, repo: String = "rmsy/shipped", accounts: [GitHubUserID] = [isaac],
                       coAuthors: [GitHubUserID]? = nil, at time: Date, weight: Int = 1,
                       isSquash: Bool = false) throws -> CommitRecord {
        try commit(number, repo: repo, accounts: accounts, coAuthors: coAuthors, receivedAt: time, landedAt: time,
                   weight: weight, isSquash: isSquash)
    }

    static func account(_ id: GitHubUserID, removedAt: Date? = nil,
                        state: LinkedAccount.State = .active) throws -> LinkedAccount {
        let linked = try time("2026-01-01T00:00:00Z")
        return LinkedAccount(id: id, login: "user\(id)", state: state, linkedAt: linked,
                             removedAt: removedAt, changedAt: removedAt ?? linked)
    }

    /// Settings with Isaac's account linked, changed at a fixed time.
    static func settings(goal: Int = 1, branchRule: BranchRule = .defaultBranchOnly,
                         accounts: [LinkedAccount]? = nil) throws -> UserSettings {
        let changed = try time("2026-12-01T00:00:00Z")
        return UserSettings(goal: Stamped(goal, changedAt: changed),
                            branchRule: Stamped(branchRule, changedAt: changed),
                            accounts: try accounts ?? [account(isaac)])
    }

    static func dayEnd(_ minutesAfterMidnight: Int) throws -> DayEnd {
        try XCTUnwrap(DayEnd(minutesAfterMidnight: minutesAfterMidnight))
    }

    static func stamped<Value: Codable & Equatable & Sendable>(_ value: Value) -> Stamped<Value> {
        Stamped(value, changedAt: Date(timeIntervalSince1970: 1_796_000_000))
    }
}
