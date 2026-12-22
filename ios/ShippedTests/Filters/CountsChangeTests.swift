// CountsChangeTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What each change to what counts writes, and when it asks first.
final class CountsChangeTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .current
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func counts(_ repo: String, _ settings: UserSettings) -> Bool {
        Filters.includes(repo: repo, settings: settings)
    }

    // MARK: Switches

    func testAnOrgsSwitchTakesItsReposWithIt() {
        var settings = UserSettings.initial
        CountsChange.repo("acme/api", counts: false).apply(to: &settings, now: now)
        CountsChange.repo("mona/site", counts: false).apply(to: &settings, now: now)

        CountsChange.owner("acme", counts: false).apply(to: &settings, now: now)
        XCTAssertFalse(counts("acme/web", settings))
        XCTAssertFalse(counts("acme/added-later", settings), "Repos added later follow it")
        CountsChange.owner("acme", counts: true).apply(to: &settings, now: now)
        XCTAssertTrue(counts("acme/api", settings), "Its own setting went with the org's switch")
        XCTAssertFalse(counts("mona/site", settings), "Another owner's repo stays")
    }

    func testOneRepoStaysOnInAnOrgThatIsOff() {
        var settings = UserSettings.initial
        CountsChange.owner("Acme", counts: false).apply(to: &settings, now: now)
        CountsChange.repo("Acme/API", counts: true).apply(to: &settings, now: now)
        XCTAssertTrue(counts("acme/api", settings))
        XCTAssertFalse(counts("acme/web", settings))
        XCTAssertFalse(counts("acme/added-later", settings))
        XCTAssertEqual(settings.repoSwitches["acme/api"], Stamped(true, changedAt: now), "Keys are lower case")
    }

    func testARepoBackToWhatItsOrgDoesFollowsItAgain() {
        var settings = UserSettings.initial
        CountsChange.repo("acme/api", counts: false).apply(to: &settings, now: now)
        XCTAssertEqual(settings.repoSwitches["acme/api"], Stamped(false, changedAt: now))
        let later = now.addingTimeInterval(60)
        CountsChange.repo("acme/api", counts: true).apply(to: &settings, now: later)
        XCTAssertEqual(settings.repoSwitches["acme/api"], Stamped(nil, changedAt: later),
                       "Kept with no value, so taking it away reaches other devices")
    }

    // MARK: Rules

    func testARepoTakesItsOwnRuleAndGivesItBack() {
        var settings = UserSettings.initial
        CountsChange.branchRule(.anyBranch).apply(to: &settings, now: now)
        CountsChange.repoRule("mona/Dotfiles", .defaultBranchOnly).apply(to: &settings, now: now)
        XCTAssertEqual(Filters.branchRule(for: "mona/dotfiles", settings: settings), .defaultBranchOnly)
        XCTAssertEqual(Filters.branchRule(for: "mona/site", settings: settings), .anyBranch)

        CountsChange.repoRule("mona/Dotfiles", nil).apply(to: &settings, now: now)
        XCTAssertEqual(Filters.branchRule(for: "mona/dotfiles", settings: settings), .anyBranch)
        XCTAssertEqual(settings.repoBranchRules["mona/dotfiles"], Stamped(nil, changedAt: now))
    }

    // MARK: Asking first

    private func drop(_ change: CountsChange, on fixture: Fixture = .whatCountsMet,
                      _ adjust: (inout AppSnapshot) -> Void = { _ in }) -> CountsDrop? {
        let now = Fixture.now(in: zone)
        var snapshot = fixture.snapshot(now: now, timeZone: zone)
        adjust(&snapshot)
        return CountsDrop.from(change, snapshot: snapshot, now: now, timeZone: zone)
    }

    func testEachChangeThatLocksAppsSaysWhatTodayDropsTo() {
        XCTAssertEqual(drop(.repo("acme/api", counts: false)), CountsDrop(counted: 3, goal: 5, nothingCounts: false))
        XCTAssertEqual(drop(.owner("mona", counts: false)), CountsDrop(counted: 2, goal: 5, nothingCounts: false))
        XCTAssertEqual(drop(.coAuthored(false)), CountsDrop(counted: 4, goal: 5, nothingCounts: false))
        XCTAssertEqual(drop(.repoRule("mona/dotfiles", .defaultBranchOnly)),
                       CountsDrop(counted: 3, goal: 5, nothingCounts: false))
        XCTAssertEqual(drop(.repoRule("mona/dotfiles", nil)), CountsDrop(counted: 3, goal: 5, nothingCounts: false))
    }

    func testAChangeThatKeepsTheGoalMetAsksNothing() {
        XCTAssertNil(drop(.repo("mona/notes", counts: false)), "It shipped nothing today")
        XCTAssertNil(drop(.branchRule(.anyBranch)))
    }

    func testAChangeWhileAppsAreLockedAsksNothing() {
        XCTAssertNil(drop(.repo("mona/hello-world", counts: false), on: .twoAccounts))
    }

    func testAChangeWhileAppsAreOpenAnywayAsksNothing() {
        XCTAssertNil(drop(.repo("mona/hello-world", counts: false), on: .passRunning))
        XCTAssertNil(drop(.owner("mona", counts: false), on: .dayOff))
    }

    func testTheLastRepoOffSaysNothingCounts() {
        let last = drop(.owner("mona", counts: false)) { snapshot in
            CountsChange.owner("acme", counts: false).apply(to: &snapshot.settings, now: .distantPast)
            // Still met without acme's two.
            snapshot.settings.goal.value = 3
        }
        XCTAssertEqual(last, CountsDrop(counted: 0, goal: 3, nothingCounts: true))
    }
}
