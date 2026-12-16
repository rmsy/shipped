// AppModelTests.swift
import XCTest
import SharedKit
@testable import Shipped

@MainActor
final class AppModelTests: XCTestCase {
    func testReadsTheFixture() {
        let model = AppModel(source: FakeStore(.twoAccounts))
        XCTAssertEqual(model.screen, .tabs)
        XCTAssertEqual(model.goal, 5)
        XCTAssertEqual(model.accounts.map(\.login), ["mona", "mona-at-acme"])
        XCTAssertNil(model.problem)
        XCTAssertNil(model.loadError)
    }

    func testRemovedAccountsAreLeftOut() {
        let model = AppModel(source: FakeStore(.gitHubNotConnected))
        XCTAssertTrue(model.accounts.isEmpty)
        XCTAssertEqual(model.problem, .gitHubNotConnected)
    }

    func testUpdatesWhenTheStoreChanges() async {
        let store = FakeStore(.threeOfFive)
        let model = AppModel(source: store)
        let watching = Task { await model.watchChanges() }
        defer { watching.cancel() }
        // Let the watch start listening.
        for _ in 0..<10 { await Task.yield() }

        var changed = store.snapshot
        changed.settings.accounts[0].state = .needsReconnect
        store.replace(changed)

        for _ in 0..<100 where model.problem == nil { await Task.yield() }
        XCTAssertEqual(model.problem, .reconnectGitHub)
    }

    func testSavingWritesThroughTheSourceAndReloads() throws {
        let store = FakeStore(.threeOfFive)
        let model = AppModel(source: store)
        var settings = model.settings
        settings.goal = Stamped(7, changedAt: store.now)
        try model.save(.settings(settings))
        XCTAssertEqual(store.snapshot.settings.goal.value, 7)
        XCTAssertEqual(model.goal, 7)
    }

    func testOnboardingStaysUntilItFinishes() throws {
        let store = FakeStore(.notSetUp)
        let model = AppModel(source: store)
        XCTAssertEqual(model.screen, .onboarding)

        // A step writes its result: the flow carries on.
        var device = try XCTUnwrap(model.device)
        device.screenTimeAllowed = true
        try model.save(.device(device))
        XCTAssertEqual(model.screen, .onboarding)

        try model.finishSetup()
        XCTAssertEqual(model.screen, .tabs)
        XCTAssertTrue(store.snapshot.setupFinished)
    }

    func testAFailedReloadKeepsWhatWasShown() {
        let source = FailingSource(Fixture.threeOfFive.snapshot(now: Fixture.now(in: .current), timeZone: .current))
        let model = AppModel(source: source)
        XCTAssertEqual(model.screen, .tabs)
        source.fails = true
        model.reload()
        XCTAssertEqual(model.screen, .tabs)
        XCTAssertEqual(model.goal, 5)
        XCTAssertNotNil(model.loadError)
        source.fails = false
        model.reload()
        XCTAssertNil(model.loadError)
    }

    func testAFailedFirstLoadShowsANewInstall() {
        let model = AppModel(source: FailingSource(nil))
        XCTAssertEqual(model.snapshot, .empty)
        XCTAssertEqual(model.screen, .onboarding)
        XCTAssertNotNil(model.loadError)
    }
}

/// Fails while `fails` is set, or always when it has no data.
@MainActor
private final class FailingSource: AppDataSource {
    struct Failure: Error {}
    let data: AppSnapshot?
    var fails = false
    init(_ data: AppSnapshot?) { self.data = data }
    var now: Date { Date(timeIntervalSince1970: 0) }
    var timeZone: TimeZone { .current }
    func load() throws -> AppSnapshot {
        guard !fails, let data else { throw Failure() }
        return data
    }
    func save(_ change: StoreChange) throws { throw Failure() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func refresh() async {}
}
