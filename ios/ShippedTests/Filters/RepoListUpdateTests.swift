// RepoListUpdateTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// Reauthorizing a device that can't update the repo list, and choosing
/// repos on GitHub.
@MainActor
final class RepoListUpdateTests: XCTestCase {
    private let store = FakeStore(.repoListOld)
    private lazy var model = AppModel(source: store)
    private let update = RepoListUpdate()
    private let mona: GitHubUserID = 1001
    private let monaAtWork: GitHubUserID = 1002

    /// Opens the list on a device with no token for `missing`, where
    /// reauthorizing first gives `answers`, in order, then works.
    private func open(missing: [GitHubUserID], answers: [GitHubConnect.Outcome] = []) async {
        let accounts = FakeGitHubAccounts(model: model, reauthorizable: missing, failingFirst: answers)
        await update.open(FakeRepoListService(store: store, accounts: accounts), accounts: accounts)
    }

    func testADeviceThatCanUpdateNeedsNothing() async {
        await open(missing: [])
        XCTAssertEqual(update.needsToken, [])
    }

    func testReauthorizingEachAccountUpdatesTheList() async {
        await open(missing: [mona, monaAtWork])
        XCTAssertEqual(update.needsToken, [mona, monaAtWork])
        await update.reauthorize(model.accounts)
        XCTAssertEqual(update.needsToken, [])
        XCTAssertNil(update.failure)
        XCTAssertFalse(update.isWorking)
        XCTAssertEqual(store.snapshot.repoCatalog.updatedAt, store.now)
    }

    func testCancellingChangesNothing() async {
        let before = store.snapshot
        await open(missing: [mona], answers: [.cancelled])
        await update.reauthorize(model.accounts)
        XCTAssertEqual(update.needsToken, [mona])
        XCTAssertNil(update.failure)
        XCTAssertFalse(update.isWorking)
        XCTAssertEqual(store.snapshot, before)
    }

    func testAnAppInstalledNowhereRunsTheWholeConnectStep() async {
        await open(missing: [mona], answers: [.appNotInstalled, .failed(.offline)])
        await update.reauthorize(model.accounts)
        XCTAssertEqual(update.failure, .connectFailed(.offline, login: "mona"), "Connecting answered")

        // Both say so: the App still isn't installed.
        let again = RepoListUpdate()
        let accounts = FakeGitHubAccounts(model: model, reauthorizable: [mona],
                                          failingFirst: [.appNotInstalled, .appNotInstalled])
        await again.open(FakeRepoListService(store: store, accounts: accounts), accounts: accounts)
        await again.reauthorize(model.accounts)
        XCTAssertEqual(again.failure, .appNotInstalled)
        XCTAssertEqual(again.needsToken, [mona])
    }

    /// The connect step links whoever signs in: the fake's is "mona-oss".
    func testConnectingAnotherAccountInsteadSaysWhichToSignInAs() async {
        await open(missing: [mona], answers: [.appNotInstalled])
        await update.reauthorize(model.accounts)
        XCTAssertEqual(update.failure, .connectFailed(.otherAccount, login: "mona"))
        XCTAssertEqual(update.needsToken, [mona])
    }

    func testAnAccountRemovedMeanwhileDoesntHoldUpTheRest() async {
        await open(missing: [mona, monaAtWork], answers: [.failed(.notLinked)])
        await update.reauthorize(model.accounts)
        XCTAssertNil(update.failure)
        XCTAssertFalse(update.needsToken.contains(monaAtWork))
    }

    func testAFailureNamesTheAccountAndTheNextTryClearsIt() async {
        await open(missing: [mona, monaAtWork], answers: [.failed(.otherAccount)])
        await update.reauthorize(model.accounts)
        XCTAssertEqual(update.failure, .connectFailed(.otherAccount, login: "mona"))
        XCTAssertEqual(update.needsToken, [mona, monaAtWork], "The rest wait for the first")
        await update.reauthorize(model.accounts)
        XCTAssertNil(update.failure)
        XCTAssertEqual(update.needsToken, [])
    }

    func testChoosingReposReadsTheListAgain() async {
        await open(missing: [])
        XCTAssertNotEqual(store.snapshot.repoCatalog.updatedAt, store.now)
        await update.chooseRepos()
        XCTAssertEqual(store.snapshot.repoCatalog.updatedAt, store.now)
    }
}
