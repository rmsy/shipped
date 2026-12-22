// RemovalFinishTests.swift
import XCTest
@testable import SharedKit

/// A removal made on a device with no key for the account arrives here
/// through iCloud, and this device, holding the key, finishes it on the
/// Worker (#389).
final class RemovalFinishTests: IngestTestCase {
    private var keys: FakeLinkKeys!
    private var tokens: FakeTokens!
    private var removed: Calls<LinkKey>!
    /// The removal's time each call to the Worker carried.
    private var times: Calls<Date?>!
    private var state = RemovalState()
    /// What the fake Worker answers next: nil for success.
    private var errors: [Error?] = []
    /// Runs during the Worker call, as another device or this one would.
    private var meanwhile: (@Sendable () throws -> Void)?

    override func setUpWithError() throws {
        try super.setUpWithError()
        keys = FakeLinkKeys([Counting.isaac: try key("a")])
        tokens = FakeTokens()
        try tokens.give(Counting.isaac)
        removed = Calls()
        times = Calls()
    }

    /// Marks the account removed at `time`, as a removal arriving through
    /// iCloud from another device would.
    private func removeElsewhere(at time: String = "2026-12-16T15:00:00Z") throws {
        let at = try Counting.time(time)
        try store.update(.settings) { LinkedAccounts.removed(Counting.isaac, at: at, in: &$0) }
    }

    /// Links the account again at `time`, as another device would.
    private func linkAgain(at time: String) throws {
        let at = try Counting.time(time)
        try store.update(.settings) { settings in
            LinkedAccounts.connected(isaacAccount, by: UUID(), at: at, in: &settings)
        }
    }

    @discardableResult
    private func finish(at time: String) async throws -> [GitHubUserID: AccountRemoval.Finish] {
        let error = errors.isEmpty ? nil : errors.removeFirst()
        let meanwhile = meanwhile
        let removal = AccountRemoval(remove: { [removed, times] account, key, removedAt in
            XCTAssertEqual(account, Counting.isaac)
            removed?.record(key)
            times?.record(removedAt)
            try meanwhile?()
            if let error { throw error }
        }, keys: keys, tokens: tokens, store: store)
        return await removal.finish(state: &state, now: try Counting.time(time))
    }

    // MARK: Acceptance

    func testARemovalArrivingWithAKeyHereRemovesTheAccountOnceAndDeletesTheKey() async throws {
        try removeElsewhere()

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")
        try await finish(at: "2026-12-16T15:10:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .finished])
        XCTAssertEqual(removed.requests, [try key("a")])
        XCTAssertNil(try keys.key(for: Counting.isaac))
        XCTAssertEqual(try tokens.accounts(), [])
        XCTAssertNotNil(try account()?.removedAt, "the account stays removed")
    }

    func testWithoutAKeyHereNothingIsAsked() async throws {
        try keys.delete(for: Counting.isaac)
        try removeElsewhere()

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertEqual(outcomes, [:])
        XCTAssertTrue(removed.requests.isEmpty)
        XCTAssertEqual(try tokens.accounts(), [Counting.isaac])
    }

    func testAnAccountLinkedAgainIsNotRemoved() async throws {
        try removeElsewhere()
        try linkAgain(at: "2026-12-16T15:01:00Z")

        try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertTrue(removed.requests.isEmpty)
        XCTAssertNotNil(try keys.key(for: Counting.isaac))
        XCTAssertEqual(state, RemovalState(), "nothing is removed")
    }

    func testALinkedAccountIsNeverRemoved() async throws {
        try await finish(at: "2026-12-16T15:05:00Z")
        XCTAssertTrue(removed.requests.isEmpty)
    }

    // MARK: Failures

    func testNoAnswerLeavesTheKeyAndTriesAgainAtTheNextPass() async throws {
        try removeElsewhere()
        errors = [WorkerError.unreachable, nil]

        let first = try await finish(at: "2026-12-16T15:05:00Z")
        XCTAssertEqual(first, [Counting.isaac: .failed(.unreachable)])
        XCTAssertNotNil(try keys.key(for: Counting.isaac))
        XCTAssertEqual(try tokens.accounts(), [Counting.isaac])

        let second = try await finish(at: "2026-12-16T15:10:00Z")
        XCTAssertEqual(second, [Counting.isaac: .finished])
        XCTAssertEqual(removed.requests.count, 2)
        XCTAssertNil(try keys.key(for: Counting.isaac))
    }

    func testARefusalIsTriedAgain() async throws {
        try removeElsewhere()
        errors = [WorkerError.worker(ErrorBody(code: .rateLimited), status: 429)]

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .failed(.refused(.rateLimited))])
        XCTAssertNotNil(try keys.key(for: Counting.isaac))
    }

    func testAnAccountTheWorkerNoLongerKnowsIsDone() async throws {
        try await assertDone(when: WorkerError.worker(ErrorBody(code: .badLinkKey), status: 401))
    }

    func testAnAccountTheWorkerCantFindIsDone() async throws {
        try await assertDone(when: WorkerError.worker(ErrorBody(code: .notFound), status: 404))
    }

    private func assertDone(when error: Error, line: UInt = #line) async throws {
        try removeElsewhere()
        errors = [error]

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .finished], line: line)
        XCTAssertNil(try keys.key(for: Counting.isaac), line: line)
        XCTAssertEqual(try tokens.accounts(), [], line: line)
    }

    func testAnUnreadableKeychainChangesNothing() async throws {
        try removeElsewhere()
        keys.readError = Locked()

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertEqual(outcomes, [:])
        XCTAssertTrue(removed.requests.isEmpty)
        XCTAssertEqual(state, RemovalState(), "the removal is first seen once the key can be read")
    }

    // MARK: Linking again

    func testLinkedAgainDuringTheCallKeepsTheNewKeyAndToken() async throws {
        try removeElsewhere()
        let newKey = try key("b"), account = isaacAccount, at = try Counting.time("2026-12-16T15:05:30Z")
        meanwhile = { [store, keys] in
            try store?.update(.settings) { LinkedAccounts.connected(account, by: UUID(), at: at, in: &$0) }
            try keys?.save(newKey, for: Counting.isaac)
        }

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .finished])
        XCTAssertEqual(try keys.key(for: Counting.isaac), newKey)
        XCTAssertEqual(try tokens.accounts(), [Counting.isaac])
    }

    func testAKeyThatCameAfterTheRemovalWaitsADay() async throws {
        // Seen with no key here; then one arrives, which may be the key of
        // linking the account again on another device, ahead of its
        // settings.
        try keys.delete(for: Counting.isaac)
        try removeElsewhere()
        try await finish(at: "2026-12-16T15:05:00Z")
        try keys.save(try key("b"), for: Counting.isaac)

        try await finish(at: "2026-12-16T15:10:00Z")
        try await finish(at: "2026-12-17T15:09:00Z")
        XCTAssertTrue(removed.requests.isEmpty)

        let outcomes = try await finish(at: "2026-12-17T15:10:00Z")
        XCTAssertEqual(outcomes, [Counting.isaac: .finished])
        XCTAssertEqual(removed.requests, [try key("b")])
    }

    func testAKeyThatReplacedTheOneSeenWaitsTooAndIsDroppedOnceLinkedAgainArrives() async throws {
        try removeElsewhere()
        errors = [WorkerError.unreachable]
        try await finish(at: "2026-12-16T15:05:00Z")
        try keys.save(try key("b"), for: Counting.isaac)

        try await finish(at: "2026-12-16T15:10:00Z")
        XCTAssertEqual(removed.requests, [try key("a")], "the new key isn't used yet")

        try linkAgain(at: "2026-12-16T15:08:00Z")
        try await finish(at: "2026-12-17T16:00:00Z")
        XCTAssertEqual(removed.requests, [try key("a")])
        XCTAssertEqual(try keys.key(for: Counting.isaac), try key("b"))
    }

    func testRemovedAgainAfterLinkingAgainIsANewRemoval() async throws {
        try removeElsewhere()
        try await finish(at: "2026-12-16T15:05:00Z")
        try linkAgain(at: "2026-12-16T16:00:00Z")
        try keys.save(try key("b"), for: Counting.isaac)
        try await finish(at: "2026-12-16T16:05:00Z")

        try removeElsewhere(at: "2026-12-16T17:00:00Z")
        let outcomes = try await finish(at: "2026-12-16T17:05:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .finished])
        XCTAssertEqual(removed.requests, [try key("a"), try key("b")])
    }

    func testARemovalWhoseTimeMovedKeepsTheWaitOfALaterKey() async throws {
        // Seen with no key; a key arrives, then another device's earlier
        // removal merges in and moves the removal's time.
        try keys.delete(for: Counting.isaac)
        try removeElsewhere(at: "2026-12-16T15:00:00Z")
        try await finish(at: "2026-12-16T15:05:00Z")
        try keys.save(try key("b"), for: Counting.isaac)
        try await finish(at: "2026-12-16T15:10:00Z")
        let earlier = try Counting.time("2026-12-16T14:00:00Z")
        try store.update(.settings) { settings in
            settings.accounts[0].removedAt = earlier
        }

        try await finish(at: "2026-12-16T15:15:00Z")
        XCTAssertTrue(removed.requests.isEmpty)
        XCTAssertEqual(state.seen[Counting.isaac]?.removedAt, earlier)

        try await finish(at: "2026-12-17T15:10:00Z")
        XCTAssertEqual(removed.requests, [try key("b")])
    }

    func testSeeingAloneKeepsTheKeyHeldWithoutAskingTheWorker() async throws {
        // A pass cut short during the Worker call has kept what `see` made.
        try keys.delete(for: Counting.isaac)
        try removeElsewhere()
        let removal = AccountRemoval(remove: { [removed] _, key, _ in removed?.record(key) }, keys: keys,
                                     tokens: tokens, store: store)
        let now = try Counting.time("2026-12-16T15:05:00Z")
        XCTAssertEqual(removal.see(&state, now: now), [:])
        XCTAssertNotNil(state.seen[Counting.isaac])
        try keys.save(try key("b"), for: Counting.isaac)

        try await finish(at: "2026-12-16T15:10:00Z")

        XCTAssertTrue(removed.requests.isEmpty, "the key came later, so it waits")
    }

    func testNothingRemovedClearsTheStateWithoutReadingTheKeychain() async throws {
        keys.readError = Locked()
        state.seen[Counting.isaac] = .init(removedAt: try Counting.time("2026-12-16T15:00:00Z"), key: nil,
                                           finishFrom: try Counting.time("2026-12-16T15:00:00Z"))

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertEqual(outcomes, [:])
        XCTAssertEqual(state, RemovalState())
    }

    // MARK: Linked again before this device knows (#419)

    func testTheWorkerIsToldWhenTheRemovalWasMade() async throws {
        try removeElsewhere(at: "2026-12-16T15:00:00Z")
        try await finish(at: "2026-12-16T15:05:00Z")
        XCTAssertEqual(times.requests, [try Counting.time("2026-12-16T15:00:00Z")])
    }

    func testAnAccountTheWorkerSaysWasLinkedAgainKeepsItsKeyAndToken() async throws {
        try removeElsewhere()
        errors = [linkedAgain]

        let outcomes = try await finish(at: "2026-12-16T15:05:00Z")

        XCTAssertEqual(outcomes, [Counting.isaac: .linkedAgain])
        XCTAssertEqual(try keys.key(for: Counting.isaac), try key("a"))
        XCTAssertEqual(try tokens.accounts(), [Counting.isaac])

        // Its settings arrive: the removal is forgotten.
        try linkAgain(at: "2026-12-16T15:01:00Z")
        try await finish(at: "2026-12-17T16:00:00Z")
        XCTAssertEqual(removed.requests.count, 1)
        XCTAssertEqual(state, RemovalState())
    }

    func testAskedAgainADayAfterTheWorkerSaidItWasLinkedAgain() async throws {
        try removeElsewhere()
        errors = [linkedAgain]
        try await finish(at: "2026-12-16T15:05:00Z")

        let early = try await finish(at: "2026-12-17T15:04:00Z")
        XCTAssertEqual(early, [:])
        XCTAssertEqual(removed.requests.count, 1)

        let later = try await finish(at: "2026-12-17T15:05:00Z")
        XCTAssertEqual(later, [Counting.isaac: .finished])
        XCTAssertEqual(removed.requests.count, 2)
    }

    private var linkedAgain: WorkerError {
        .worker(ErrorBody(code: .conflict), status: 409)
    }

    // MARK: Two devices

    func testTwoDevicesHoldingTheKeyEachTryAndTheSecondCountsTheRefusalAsDone() async throws {
        try removeElsewhere()
        let first = try await finish(at: "2026-12-16T15:05:00Z")

        // The second device: its own state, and its copy of the key before
        // iCloud Keychain deletes it.
        state = RemovalState()
        try keys.save(try key("a"), for: Counting.isaac)
        errors = [WorkerError.worker(ErrorBody(code: .badLinkKey), status: 401)]
        let second = try await finish(at: "2026-12-16T15:05:10Z")

        XCTAssertEqual(first, [Counting.isaac: .finished])
        XCTAssertEqual(second, [Counting.isaac: .finished])
        XCTAssertEqual(removed.requests.count, 2)
        XCTAssertNil(try keys.key(for: Counting.isaac))
    }

    // MARK: Rules

    func testSeenKeepsAKnownRemovalAndDropsALinkedAccount() throws {
        var settings = try store.read(.settings)
        let at = try Counting.time("2026-12-16T15:00:00Z"), now = try Counting.time("2026-12-16T15:05:00Z")
        LinkedAccounts.removed(Counting.isaac, at: at, in: &settings)
        let held = [Counting.isaac: try key("a")]

        let first = AccountRemoval.seen(settings, keys: held, before: RemovalState(), now: now)
        let hash = AccountRemoval.hash(try key("a"))
        XCTAssertEqual(first.seen, [Counting.isaac: .init(removedAt: at, key: hash, finishFrom: now)])

        let later = try Counting.time("2026-12-16T18:00:00Z")
        XCTAssertEqual(AccountRemoval.seen(settings, keys: held, before: first, now: later), first)

        LinkedAccounts.connected(isaacAccount, by: UUID(), at: later, in: &settings)
        XCTAssertEqual(AccountRemoval.seen(settings, keys: held, before: first, now: later), RemovalState())
    }

    func testTheHashIsNotTheKey() throws {
        let key = try key("a")
        XCTAssertFalse(AccountRemoval.hash(key).contains(key.rawValue))
        XCTAssertEqual(AccountRemoval.hash(key).count, 64)
    }
}

/// A keychain that can't be read yet, as before the first unlock.
private struct Locked: Error {}
