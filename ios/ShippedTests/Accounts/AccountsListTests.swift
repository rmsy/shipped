// AccountsListTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// What GitHub accounts lists, what each action's outcome leaves on the
/// screen, and the fake the scenes run on.
@MainActor
final class AccountsListTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago") ?? .current

    private func snapshot(_ fixture: Fixture) -> AppSnapshot {
        fixture.snapshot(now: Fixture.now(in: zone), timeZone: zone)
    }

    private func rows(_ data: AppSnapshot, reauthorize: [GitHubUserID] = []) -> [AccountRow] {
        AccountsList.rows(settings: data.settings, today: data.days.last, timeZone: zone, reauthorize: reauthorize)
    }

    private func account(_ id: GitHubUserID, _ login: String) -> LinkedAccount {
        LinkedAccount(id: id, login: login, linkedAt: Fixture.now(in: zone), changedAt: Fixture.now(in: zone))
    }

    // MARK: Rows

    func testEachLinkedAccountShowsWhatItShippedToday() {
        XCTAssertEqual(rows(snapshot(.twoAccounts)), [
            AccountRow(id: 1001, login: "mona", status: .shipped(2)),
            AccountRow(id: 1002, login: "mona-at-acme", status: .shipped(2)),
        ])
        XCTAssertEqual(rows(snapshot(.firstDay)).map(\.status), [.shipped(0)])
    }

    func testRemovedAccountsAreLeftOut() {
        XCTAssertTrue(rows(snapshot(.gitHubNotConnected)).isEmpty)
    }

    func testAnAccountToReconnectSaysSoInsteadOfItsCount() {
        XCTAssertEqual(rows(snapshot(.accountToReconnect)).map(\.status), [.shipped(2), .reconnect])
    }

    func testAnAccountToReauthorizeHereSaysSo() {
        XCTAssertEqual(rows(snapshot(.twoAccounts), reauthorize: [1002]).map(\.status), [.shipped(2), .reauthorize])
    }

    func testReconnectingComesBeforeReauthorizing() {
        XCTAssertEqual(rows(snapshot(.accountToReconnect), reauthorize: [1002]).map(\.status),
                       [.shipped(2), .reconnect], "Reauthorizing here can't fix what GitHub refused")
    }

    func testACommitTwoAccountsShareCountsInBothRows() throws {
        var data = snapshot(.twoAccounts)
        let today = data.days.count - 1
        data.days[today].commits[0].accounts = [1001, 1002]
        XCTAssertEqual(rows(data).map(\.status), [.shipped(2), .shipped(3)])
        let total = try DayProgress.counted(data.days[today], settings: data.settings, timeZone: zone)
        XCTAssertEqual(total, 4, "Once toward the goal")
    }

    func testOnlyCountedCommitsAndTheirWeightCount() {
        var data = snapshot(.twoAccounts)
        let today = data.days.count - 1
        // A squash of three, and a commit to a repo that doesn't count.
        data.days[today].commits[0].weight = 3
        data.settings.repoSwitches["acme/web"] = Stamped(false, changedAt: Fixture.now(in: zone))
        XCTAssertEqual(rows(data).map(\.status), [.shipped(4), .shipped(0)])
    }

    func testCoAuthoredCommitsCountOnlyWhileTheyCount() {
        var data = snapshot(.twoAccounts)
        let today = data.days.count - 1
        data.days[today].commits[0].accounts = [1001, 1002]
        data.days[today].commits[0].coAuthors = [1002]
        XCTAssertEqual(rows(data).map(\.status), [.shipped(2), .shipped(3)])
        data.settings.coAuthored = Stamped(false, changedAt: Fixture.now(in: zone))
        XCTAssertEqual(rows(data).map(\.status), [.shipped(2), .shipped(2)])
    }

    func testNoRecordForTodayStillListsTheAccounts() {
        let data = snapshot(.twoAccounts)
        XCTAssertEqual(AccountsList.rows(settings: data.settings, today: nil, timeZone: zone, reauthorize: [])
            .map(\.status), [.shipped(nil), .shipped(nil)])
    }

    func testUsernamesKeepTheirHyphensOnOneLine() {
        XCTAssertEqual(AccountsText.unbroken("mona-at-acme"), "mona\u{2011}at\u{2011}acme")
        XCTAssertEqual(AccountsText.unbroken("mona"), "mona")
    }

    // MARK: Outcomes

    private let linked: Set<GitHubUserID> = [1001, 1002]

    private func after(_ outcome: GitHubConnect.Outcome, for action: AccountAction) -> AccountsResult {
        AccountsResult.after(outcome, for: action, linkedBefore: linked)
    }

    func testAddingAnAccountShowsItAdded() {
        let added = account(1003, "mona-oss")
        XCTAssertEqual(after(.connected(added), for: .add), AccountsResult(added: added))
    }

    func testAddingALinkedAccountSaysSo() {
        let mona = account(1001, "mona")
        XCTAssertEqual(after(.alreadyLinked(mona), for: .add), AccountsResult(notice: .alreadyLinked(login: "mona")))
        XCTAssertFalse(AccountsNotice.alreadyLinked(login: "mona").canRetry)
    }

    func testAddingALinkedAccountThatNeededFixingIsNotAdded() {
        // The connect step answers "connected" for a linked account it
        // reconnected, or gave this device a key for.
        XCTAssertEqual(after(.connected(account(1002, "mona-at-acme")), for: .add), .nothing)
    }

    func testReconnectingOrReauthorizingTheAccountShowsNothingMore() {
        let acme = account(1002, "mona-at-acme")
        XCTAssertEqual(after(.connected(acme), for: .reconnect(1002, login: "mona-at-acme")), .nothing)
        XCTAssertEqual(after(.connected(acme), for: .reauthorize(1002, login: "mona-at-acme")), .nothing)
    }

    func testReconnectingThroughTheConnectStepAsANewAccountAddsIt() {
        let other = account(1003, "mona-oss")
        XCTAssertEqual(after(.connected(other), for: .reconnect(1002, login: "mona-at-acme")),
                       AccountsResult(added: other))
        XCTAssertEqual(after(.alreadyLinked(account(1001, "mona")), for: .reconnect(1002, login: "mona-at-acme")),
                       AccountsResult(notice: .alreadyLinked(login: "mona")))
    }

    func testCancellingShowsNothing() {
        XCTAssertEqual(after(.cancelled, for: .add), .nothing)
        XCTAssertEqual(after(.cancelled, for: .reauthorize(1001, login: "mona")), .nothing)
    }

    func testEachConnectFailureSaysWhyAndCanBeTriedAgain() {
        let failures: [GitHubConnect.Failure] = [.offline, .gitHubRefused, .signInFailed, .otherAccount, .tryLater,
                                                 .server, .notSaved]
        for failure in failures {
            let result = after(.failed(failure), for: .add)
            XCTAssertEqual(result, AccountsResult(notice: .connectFailed(failure, login: nil)), "\(failure)")
            XCTAssertTrue(result.notice?.canRetry == true, "\(failure)")
        }
        XCTAssertEqual(after(.appNotInstalled, for: .add), AccountsResult(notice: .appNotInstalled))
        XCTAssertTrue(AccountsNotice.appNotInstalled.canRetry)
    }

    func testSigningInAsAnotherAccountNamesTheOneToSignInAs() {
        let actions: [AccountAction] = [.reauthorize(1002, login: "mona-at-acme"),
                                        .reconnect(1002, login: "mona-at-acme")]
        for action in actions {
            XCTAssertEqual(after(.failed(.otherAccount), for: action),
                           AccountsResult(notice: .connectFailed(.otherAccount, login: "mona-at-acme")), "\(action)")
        }
    }

    func testAnAccountRemovedMeanwhileIsNotTriedAgain() {
        let result = after(.failed(.notLinked), for: .reauthorize(1002, login: "mona-at-acme"))
        XCTAssertEqual(result.notice?.canRetry, false)
    }

    func testRemovingShowsNothingUnlessItFailed() {
        XCTAssertEqual(AccountsResult.after(.removed, removing: "mona"), .nothing)
        for outcome: AccountRemoval.Outcome in [.failed(.unreachable), .keychainUnavailable, .notSaved] {
            let result = AccountsResult.after(outcome, removing: "mona")
            XCTAssertEqual(result, AccountsResult(notice: .removeFailed(login: "mona")), "\(outcome)")
            XCTAssertTrue(result.notice?.canRetry == true)
        }
    }

    // MARK: The fake

    func testTheFakeAddsAnAccountThenSaysItIsLinked() async {
        let model = AppModel(source: FakeStore(.twoAccounts, timeZone: zone))
        let fake = FakeGitHubAccounts(model: model)
        guard case .connected(let added) = await fake.connect() else { return XCTFail("Not added") }
        XCTAssertEqual(added.login, "mona-oss")
        XCTAssertEqual(model.accounts.map(\.login), ["mona", "mona-at-acme", "mona-oss"])
        guard case .alreadyLinked = await fake.connect() else { return XCTFail("Added twice") }
        XCTAssertEqual(model.accounts.count, 3)
    }

    func testTheFakeReauthorizingAnAccountToReconnectFixesIt() async {
        let model = AppModel(source: FakeStore(.accountToReconnect, timeZone: zone))
        let fake = FakeGitHubAccounts(model: model)
        guard case .connected(let entry) = await fake.reauthorize(1002) else { return XCTFail("Not reconnected") }
        XCTAssertEqual(entry.id, 1002)
        XCTAssertEqual(model.accounts.map(\.state), [.active, .active])
    }

    func testTheFakeAnswersItsFailuresFirst() async {
        let model = AppModel(source: FakeStore(.twoAccounts, timeZone: zone))
        let fake = FakeGitHubAccounts(model: model, failingFirst: [.failed(.offline)], removalsFailing: 1)
        let first = await fake.connect()
        XCTAssertEqual(first, .failed(.offline))
        let second = await fake.connect()
        guard case .connected = second else { return XCTFail("\(second)") }
        let removal = await fake.remove(1001)
        XCTAssertEqual(removal, .failed(.unreachable))
        XCTAssertEqual(model.accounts.count, 3)
    }

    func testTheFakeReauthorizesOnlyThatAccount() async {
        let model = AppModel(source: FakeStore(.twoAccounts, timeZone: zone))
        let fake = FakeGitHubAccounts(model: model, reauthorizable: [1001, 1002])
        guard case .connected = await fake.reauthorize(1002) else { return XCTFail("Not reauthorized") }
        XCTAssertEqual(fake.reauthorizable, [1001])
    }

    /// Removing the last account leaves "GitHub isn't connected" in place
    /// of the tabs, and nothing locks.
    func testRemovingTheLastAccountLeavesNothingToLock() async throws {
        let model = AppModel(source: FakeStore(.threeOfFive, timeZone: zone))
        let device = try XCTUnwrap(model.device)
        XCTAssertNil(LockDecision.setupProblem(device: device, appsReadable: true, settings: model.settings,
                                               setupFinished: true), "Set up: it locks")

        let removal = await FakeGitHubAccounts(model: model).remove(1001)
        XCTAssertEqual(removal, .removed)
        XCTAssertTrue(model.accounts.isEmpty)
        XCTAssertEqual(model.problem, .gitHubNotConnected)
        XCTAssertEqual(LockDecision.setupProblem(device: device, appsReadable: true, settings: model.settings,
                                                 setupFinished: true), .notSetUp)
        XCTAssertEqual(model.settings.accounts.first?.removedAt, model.now, "Kept, marked removed")
    }

    func testTheModelGivesAFixtureOneFakeThatLasts() {
        let model = AppModel(source: FakeStore(.twoAccounts, timeZone: zone))
        XCTAssertTrue(model.gitHubAccounts is FakeGitHubAccounts)
        XCTAssertTrue(model.gitHubAccounts === model.gitHubAccounts)
    }
}
