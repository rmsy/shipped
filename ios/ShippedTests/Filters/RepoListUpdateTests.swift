// RepoListUpdateTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// Reauthorizing a device that can't update the repo list, and choosing
/// repos on GitHub.
@MainActor
final class RepoListUpdateTests: XCTestCase {
    private let store = FakeStore(.repoListOld)
    private let update = RepoListUpdate()
    private let mona: GitHubUserID = 1001
    private let monaAtWork: GitHubUserID = 1002

    private var accounts: [LinkedAccount] { store.snapshot.settings.accounts }

    private func service(missing: [GitHubUserID], answers: [GitHubConnect.Outcome] = []) -> FakeRepoListService {
        FakeRepoListService(store: store, missing: missing, answers: answers)
    }

    func testADeviceThatCanUpdateNeedsNothing() async {
        await update.open(service(missing: []))
        XCTAssertEqual(update.needsToken, [])
    }

    func testReauthorizingEachAccountUpdatesTheList() async {
        await update.open(service(missing: [mona, monaAtWork]))
        XCTAssertEqual(update.needsToken, [mona, monaAtWork])
        await update.reauthorize(accounts)
        XCTAssertEqual(update.needsToken, [])
        XCTAssertNil(update.failure)
        XCTAssertFalse(update.isWorking)
        XCTAssertEqual(store.snapshot.repoCatalog.updatedAt, store.now)
    }

    func testCancellingChangesNothing() async {
        let before = store.snapshot
        await update.open(service(missing: [mona], answers: [.cancelled]))
        await update.reauthorize(accounts)
        XCTAssertEqual(update.needsToken, [mona])
        XCTAssertNil(update.failure)
        XCTAssertFalse(update.isWorking)
        XCTAssertEqual(store.snapshot, before)
    }

    func testAnAppInstalledNowhereRunsTheWholeConnectStep() async {
        await update.open(service(missing: [mona], answers: [.appNotInstalled]))
        await update.reauthorize(accounts)
        XCTAssertEqual(update.needsToken, [])
        XCTAssertNil(update.failure)
    }

    func testAFailureNamesTheAccountAndTheNextTryClearsIt() async {
        await update.open(service(missing: [mona, monaAtWork], answers: [.failed(.otherAccount)]))
        await update.reauthorize(accounts)
        XCTAssertEqual(update.failure, .connectFailed(.otherAccount, login: "mona"))
        XCTAssertEqual(update.needsToken, [mona, monaAtWork], "The rest wait for the first")
        await update.reauthorize(accounts)
        XCTAssertNil(update.failure)
        XCTAssertEqual(update.needsToken, [])
    }

    func testChoosingReposReadsTheListAgain() async {
        await update.open(service(missing: []))
        XCTAssertNotEqual(store.snapshot.repoCatalog.updatedAt, store.now)
        await update.chooseRepos()
        XCTAssertEqual(store.snapshot.repoCatalog.updatedAt, store.now)
    }
}
