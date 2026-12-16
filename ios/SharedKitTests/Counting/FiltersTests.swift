// FiltersTests.swift
import XCTest
@testable import SharedKit

final class FiltersTests: XCTestCase {
    private func settings(owners: [String: Bool] = [:], repos: [String: Bool?] = [:]) throws -> UserSettings {
        var settings = try Counting.settings()
        settings.ownerSwitches = owners.mapValues { Counting.stamped($0) }
        settings.repoSwitches = repos.mapValues { Counting.stamped($0) }
        return settings
    }

    // MARK: Orgs and repos

    func testAnOrgOffWithOneOfItsReposOn() throws {
        let settings = try settings(owners: ["acme-co": false], repos: ["acme-co/site": true])
        XCTAssertTrue(Filters.includes(repo: "acme-co/site", settings: settings))
        XCTAssertFalse(Filters.includes(repo: "acme-co/api", settings: settings))
    }

    func testAnOrgOnWithOneRepoOff() throws {
        let settings = try settings(owners: ["acme-co": true], repos: ["acme-co/site": false])
        XCTAssertFalse(Filters.includes(repo: "acme-co/site", settings: settings))
        XCTAssertTrue(Filters.includes(repo: "acme-co/api", settings: settings))
    }

    func testARepoNotInTheListFollowsItsOrg() throws {
        let settings = try settings(owners: ["acme-co": false, "rmsy": true], repos: ["acme-co/site": true])
        XCTAssertFalse(Filters.includes(repo: "acme-co/brand-new", settings: settings))
        XCTAssertTrue(Filters.includes(repo: "rmsy/brand-new", settings: settings))
    }

    func testARepoWhoseOwnSettingWasClearedFollowsItsOrg() throws {
        let settings = try settings(owners: ["acme-co": false], repos: ["acme-co/site": nil])
        XCTAssertFalse(Filters.includes(repo: "acme-co/site", settings: settings))
    }

    func testAnOrgWithNoSettingCounts() throws {
        let settings = try settings(owners: ["acme-co": false])
        XCTAssertTrue(Filters.includes(repo: "rmsy/shipped", settings: settings))
        XCTAssertTrue(Filters.includes(repo: "rmsy/shipped", settings: try Counting.settings()))
    }

    func testReposCompareCaseInsensitively() throws {
        let settings = try settings(owners: ["acme-co": false], repos: ["acme-co/site": true])
        XCTAssertTrue(Filters.includes(repo: "Acme-Co/Site", settings: settings))
        XCTAssertFalse(Filters.includes(repo: "ACME-CO/api", settings: settings))
    }

    // MARK: Branch rules

    func testARepoOverridesTheGlobalBranchRuleEachWay() throws {
        var settings = try Counting.settings(branchRule: .defaultBranchOnly)
        settings.repoBranchRules = ["rmsy/shipped": Counting.stamped(.anyBranch),
                                    "rmsy/old": Counting.stamped(nil)]
        XCTAssertEqual(Filters.branchRule(for: "rmsy/shipped", settings: settings), .anyBranch)
        XCTAssertEqual(Filters.branchRule(for: "RMSY/Shipped", settings: settings), .anyBranch)
        XCTAssertEqual(Filters.branchRule(for: "rmsy/old", settings: settings), .defaultBranchOnly)
        XCTAssertEqual(Filters.branchRule(for: "rmsy/other", settings: settings), .defaultBranchOnly)

        settings.branchRule = Counting.stamped(.anyBranch)
        settings.repoBranchRules = ["rmsy/shipped": Counting.stamped(.defaultBranchOnly)]
        XCTAssertEqual(Filters.branchRule(for: "rmsy/shipped", settings: settings), .defaultBranchOnly)
        XCTAssertEqual(Filters.branchRule(for: "rmsy/other", settings: settings), .anyBranch)
    }

    // MARK: Accounts

    func testAnAccountCountsUntilItIsRemoved() throws {
        let removed = try Counting.time("2026-12-15T18:00:00Z")
        let settings = try Counting.settings(accounts: [try Counting.account(Counting.isaac, removedAt: removed)])
        XCTAssertTrue(Filters.isLinked([Counting.isaac], at: removed.addingTimeInterval(-1), settings: settings))
        XCTAssertFalse(Filters.isLinked([Counting.isaac], at: removed, settings: settings))
    }

    func testAnAccountThatNeedsReconnectingIsStillLinked() throws {
        let settings = try Counting.settings(accounts: [try Counting.account(Counting.isaac, state: .needsReconnect)])
        XCTAssertTrue(Filters.isLinked([Counting.isaac], at: Date(), settings: settings))
    }

    func testAnAccountThatWasNeverLinkedDoesNotCount() throws {
        let settings = try Counting.settings()
        XCTAssertFalse(Filters.isLinked([Counting.work], at: Date(), settings: settings))
        XCTAssertFalse(Filters.isLinked([], at: Date(), settings: settings))
        XCTAssertTrue(Filters.isLinked([Counting.work, Counting.isaac], at: Date(), settings: settings))
    }

    // MARK: Co-authored commits

    func testCoAuthorsStopCountingOnlyWhenTheSettingIsOff() throws {
        let time = try Counting.time("2026-12-15T18:00:00Z")
        let commit = try Counting.direct(1, accounts: [Counting.isaac, Counting.work],
                                         coAuthors: [Counting.isaac], at: time)
        var settings = try Counting.settings()
        XCTAssertEqual(Filters.accounts(of: commit, settings: settings), [Counting.isaac, Counting.work])
        settings.coAuthored = Counting.stamped(false)
        XCTAssertEqual(Filters.accounts(of: commit, settings: settings), [Counting.work])
        let unknown = try Counting.direct(2, accounts: [Counting.isaac], at: time)
        XCTAssertEqual(Filters.accounts(of: unknown, settings: settings), [Counting.isaac])
    }
}
