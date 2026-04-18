// ReconcilerTests.swift
import XCTest
@testable import SharedKit

/// The `Reconciler` is exercised via an injected `URLProtocol` that fakes the
/// GitHub REST responses used by `GitHubClient.fetchTodayCounts`.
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

        let outcome = try await Reconciler.reconcile(client: makeClient(), storage: storage)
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

        let outcome = try await Reconciler.reconcile(client: makeClient(), storage: storage)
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

    func testReconcileFailsWhenNotSignedIn() async {
        let storage = AppGroupStorage(defaults: defaults)
        do {
            _ = try await Reconciler.reconcile(client: makeClient(), storage: storage)
            XCTFail("expected ReconcilerError.notSignedIn")
        } catch let e as ReconcilerError {
            XCTAssertEqual(e, .notSignedIn)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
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
