// CountsListTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What the What counts screens list, from the synced repo list and the
/// settings.
final class CountsListTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .current

    private func catalog(_ owners: [String], _ repos: [String]) -> RepoCatalog {
        RepoCatalog(owners: owners.map { .init(login: $0, isOrganization: false) },
                    repos: repos.map { .init(fullName: $0, isPrivate: false) }, updatedAt: nil)
    }

    func testOwnersAndReposAreAlphabeticalWithTheirCounts() {
        var settings = UserSettings.initial
        CountsChange.repo("Mona/zeta", counts: false).apply(to: &settings, now: .distantPast)
        let owners = CountsList.owners(settings, catalog: catalog(["Mona", "acme"],
                                                                  ["Mona/zeta", "mona/Alpha", "acme/web"]))
        XCTAssertEqual(owners.map(\.login), ["acme", "Mona"], "Spelled as GitHub spells the owner")
        XCTAssertEqual(owners[1].repos.map(\.name), ["Alpha", "zeta"])
        XCTAssertEqual(owners[1].counting, 1)
        XCTAssertEqual(owners[0].counting, 1)
    }

    func testAnOwnerWithNoReposAndARepoWithNoOwnerAreListed() {
        let owners = CountsList.owners(.initial, catalog: catalog(["empty"], ["lone/repo"]))
        XCTAssertEqual(owners.map(\.login), ["empty", "lone"])
        XCTAssertEqual(owners[0].repos, [])
    }

    func testNothingCountsOnlyOnceEveryListedRepoIsOff() {
        let listed = catalog(["mona", "acme"], ["mona/site", "acme/web"])
        var settings = UserSettings.initial
        XCTAssertFalse(CountsList.nothingCounts(settings, catalog: listed))
        CountsChange.owner("mona", counts: false).apply(to: &settings, now: .distantPast)
        XCTAssertFalse(CountsList.nothingCounts(settings, catalog: listed))
        CountsChange.repo("acme/web", counts: false).apply(to: &settings, now: .distantPast)
        XCTAssertTrue(CountsList.nothingCounts(settings, catalog: listed))
        XCTAssertFalse(CountsList.nothingCounts(settings, catalog: catalog([], [])), "Nothing is listed yet")
    }

    func testOwnRulesKeepOnesNoLongerListed() {
        var settings = UserSettings.initial
        CountsChange.repoRule("Mona/Site", .anyBranch).apply(to: &settings, now: .distantPast)
        CountsChange.repoRule("gone/repo", .defaultBranchOnly).apply(to: &settings, now: .distantPast)
        CountsChange.repoRule("mona/notes", .anyBranch).apply(to: &settings, now: .distantPast)
        CountsChange.repoRule("mona/notes", nil).apply(to: &settings, now: .distantPast)
        XCTAssertEqual(CountsList.ownRules(settings, catalog: catalog(["Mona"], ["Mona/Site", "Mona/notes"])),
                       [RepoRule(fullName: "gone/repo", rule: .defaultBranchOnly),
                        RepoRule(fullName: "Mona/Site", rule: .anyBranch)])
    }

    /// A repo that is off still says what it shipped today, by the branch
    /// and co-author rules.
    func testShippedTodayCountsReposThatAreOff() throws {
        let snapshot = Fixture.whatCountsMet.snapshot(now: Fixture.now(in: zone), timeZone: zone)
        var settings = snapshot.settings
        CountsChange.owner("acme", counts: false).apply(to: &settings, now: .distantPast)
        XCTAssertEqual(CountsList.shippedToday(snapshot.days.last, settings: settings, timeZone: zone),
                       ["acme/api": 2, "mona/hello-world": 1, "mona/dotfiles": 2])
        CountsChange.repoRule("mona/dotfiles", nil).apply(to: &settings, now: .distantPast)
        CountsChange.coAuthored(false).apply(to: &settings, now: .distantPast)
        XCTAssertEqual(CountsList.shippedToday(snapshot.days.last, settings: settings, timeZone: zone),
                       ["acme/api": 2])
        XCTAssertEqual(CountsList.shippedToday(nil, settings: settings, timeZone: zone), [:])
    }

    func testSearchKeepsMatchingReposUnderTheirOwner() {
        let owners = CountsList.owners(.initial, catalog: catalog(["mona", "acme"],
                                                                  ["mona/site", "mona/notes", "acme/web"]))
        XCTAssertEqual(CountsList.matching(" SITE ", in: owners).flatMap(\.repos).map(\.fullName), ["mona/site"])
        XCTAssertEqual(CountsList.matching("acme", in: owners).map(\.login), ["acme"], "The owner's name matches too")
        XCTAssertEqual(CountsList.matching("", in: owners), owners)
        XCTAssertEqual(CountsList.matching("zzz", in: owners), [])
    }
}
