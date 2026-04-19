// ReconcilerTests.swift
import XCTest
@testable import SharedKit

/// The `Reconciler` is exercised via an injected `URLProtocol` that fakes the
/// GitHub REST responses used by `GitHubClient.fetchTodayCounts`. A recording
/// `ShieldSyncing` mock also verifies that every reconcile resolves the
/// shield state — this is the contract `Reconciler.reconcile` enforces so
/// the three production callers (DashboardView, ShieldAction, BGRefresh)
/// can't forget to call sync.
final class ReconcilerTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "ReconcilerTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        MockURLProtocol.reset()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func makeClient() -> GitHubClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        return GitHubClient(session: session, tokenProvider: { "token" })
    }

    private func makeSyncer() -> RecordingReconcilerSyncer { RecordingReconcilerSyncer() }

    func testReconcileOverwritesProgress() async throws {
        let storage = AppGroupStorage(defaults: defaults)
        storage.userLogin = "alice"
        storage.goal = Goal(commits: 1, combiner: .all)
        storage.dailyProgress = DailyProgress(date: Date(), commits: 99) // stale

        MockURLProtocol.handler = { request in
            let url = request.url!.absoluteString
            if url.contains("/search/commits") {
                return MockURLProtocol.json(#"{"items":[]}"#)
            }
            if url.contains("/search/issues") {
                return MockURLProtocol.json(#"{"items":[]}"#)
            }
            return MockURLProtocol.json("{}")
        }

        let syncer = makeSyncer()
        let outcome = try await Reconciler.reconcile(
            client: makeClient(),
            storage: storage,
            shieldSyncer: syncer
        )
        XCTAssertEqual(syncer.calls, 1, "reconcile must sync the shield")
        XCTAssertEqual(outcome.progress.commits, 0)
        XCTAssertFalse(outcome.newlyUnlocked)
    }

    func testReconcileReportsNewlyUnlocked() async throws {
        let storage = AppGroupStorage(defaults: defaults)
        storage.userLogin = "alice"
        storage.goal = Goal(prsClosed: 1, combiner: .all)
        storage.dailyProgress = DailyProgress(date: Date())

        MockURLProtocol.handler = { request in
            let url = request.url!.absoluteString
            if url.contains("type:pr") {
                return MockURLProtocol.json(#"{"items":[{"repository_url":"https://api.github.com/repos/acme/widget"}]}"#)
            }
            if url.contains("type:issue") {
                return MockURLProtocol.json(#"{"items":[]}"#)
            }
            if url.contains("/search/commits") {
                return MockURLProtocol.json(#"{"items":[]}"#)
            }
            return MockURLProtocol.json(#"{"items":[]}"#)
        }

        let syncer = makeSyncer()
        let outcome = try await Reconciler.reconcile(
            client: makeClient(),
            storage: storage,
            shieldSyncer: syncer
        )
        XCTAssertEqual(syncer.calls, 1, "reconcile must sync the shield")
        XCTAssertEqual(outcome.progress.prsClosed, 1)
        XCTAssertTrue(outcome.newlyUnlocked)
        XCTAssertNotNil(outcome.progress.unlockedAt)
    }

    func testReconcileUsesResetTimeBoundary() async throws {
        let storage = AppGroupStorage(defaults: defaults)
        storage.userLogin = "alice"
        storage.goal = Goal(commits: 1, combiner: .all)
        // 4:00 AM reset (240 minutes past midnight).
        storage.resetTimeOfDayMinutes = 240
        storage.dailyProgress = DailyProgress(date: Date())

        // Current time = 2:00 AM UTC on 2026-04-18 → boundary must be
        // 2026-04-17T04:00:00Z (yesterday's reset).
        let tz = TimeZone(identifier: "UTC")!
        let cal = {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }()
        let now = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 2, minute: 0, second: 0
        ))!

        var seenCommitsQuery: String?
        MockURLProtocol.handler = { request in
            let url = request.url!.absoluteString
            if url.contains("/search/commits") {
                seenCommitsQuery = url
                return MockURLProtocol.json(#"{"items":[]}"#)
            }
            if url.contains("/search/issues") {
                return MockURLProtocol.json(#"{"items":[]}"#)
            }
            return MockURLProtocol.json(#"{"items":[]}"#)
        }

        _ = try await Reconciler.reconcile(client: makeClient(),
                                           storage: storage,
                                           shieldSyncer: makeSyncer(),
                                           timezone: tz,
                                           now: now)

        let q = try XCTUnwrap(seenCommitsQuery)
        // URL-encoded "committer-date:>=2026-04-17T04:00:00Z" — the colon and
        // `>=` are percent-encoded; the underlying date substring is the
        // yesterday-reset boundary.
        XCTAssertTrue(
            q.contains("2026-04-17T04") || q.contains("2026-04-17T04%3A00"),
            "expected the query to carry yesterday's 04:00 boundary, got \(q)"
        )
    }

    func testReconcilePreservesUnlockedAtWhenBoundaryUnchanged() async throws {
        let storage = AppGroupStorage(defaults: defaults)
        storage.userLogin = "alice"
        storage.goal = Goal(commits: 1, combiner: .all)
        storage.resetTimeOfDayMinutes = 240

        let tz = TimeZone(identifier: "UTC")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        // now = 2026-04-18 06:00 UTC → today's boundary = 2026-04-18 04:00 UTC.
        let now = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 6, minute: 0, second: 0
        ))!
        let boundary = GitHubClient.mostRecentResetBoundary(
            now: now, resetMinutesPastMidnight: 240, timezone: tz
        )
        let priorUnlock = cal.date(from: DateComponents(
            year: 2026, month: 4, day: 18, hour: 5, minute: 30
        ))!
        storage.dailyProgress = DailyProgress(date: boundary,
                                              commits: 5,
                                              unlockedAt: priorUnlock)

        MockURLProtocol.handler = { request in
            let url = request.url!.absoluteString
            if url.contains("/search/commits") {
                return MockURLProtocol.json(#"{"items":[{"repository":{"full_name":"acme/widget"}}]}"#)
            }
            return MockURLProtocol.json(#"{"items":[]}"#)
        }

        let outcome = try await Reconciler.reconcile(client: makeClient(),
                                                     storage: storage,
                                                     shieldSyncer: makeSyncer(),
                                                     timezone: tz,
                                                     now: now)
        XCTAssertEqual(outcome.progress.unlockedAt, priorUnlock,
                       "existing unlock instant must survive reconcile when the day hasn't rolled over")
        XCTAssertFalse(outcome.newlyUnlocked)
    }

    func testReconcileFailsWhenNotSignedIn() async {
        let storage = AppGroupStorage(defaults: defaults)
        do {
            _ = try await Reconciler.reconcile(client: makeClient(),
                                               storage: storage,
                                               shieldSyncer: makeSyncer())
            XCTFail("expected ReconcilerError.notSignedIn")
        } catch let e as ReconcilerError {
            XCTAssertEqual(e, .notSignedIn)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }
}

/// Records `sync` invocations so tests can assert the reconcile → sync
/// invariant. Separate from `StateMutatorTests`' recorder to keep this
/// suite self-contained.
final class RecordingReconcilerSyncer: ShieldSyncing, @unchecked Sendable {
    private(set) var calls = 0

    func sync(storage: AppGroupStorage) -> Bool {
        calls += 1
        return GoalEvaluator.isMet(goal: storage.goal, progress: storage.dailyProgress)
    }
}

/// Lightweight `URLProtocol` for stubbing the GitHub REST responses.
final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Data, HTTPURLResponse))?

    static func reset() { handler = nil }

    static func json(_ body: String, status: Int = 200) -> (Data, HTTPURLResponse) {
        let data = body.data(using: .utf8)!
        let resp = HTTPURLResponse(url: URL(string: "https://example.com")!,
                                   statusCode: status,
                                   httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "application/json"])!
        return (data, resp)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let handler = MockURLProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: NSError(domain: "mock", code: -1))
            return
        }
        let (data, response) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
