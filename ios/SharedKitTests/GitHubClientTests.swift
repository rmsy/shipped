// GitHubClientTests.swift
import XCTest
@testable import SharedKit

/// Unit tests for `GitHubClient`'s `/user/installations` call.
final class GitHubClientTests: XCTestCase {
    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func makeClient() -> GitHubClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        return GitHubClient(session: session, tokenProvider: { "token" })
    }

    // MARK: - fetchInstallationIds

    func testFetchInstallationIdsReturnsIds() async throws {
        var seenPath: String?
        MockURLProtocol.handler = { req in
            seenPath = req.url!.absoluteString
            return MockURLProtocol.json(#"""
            {"total_count":2,"installations":[{"id":42,"other":"ignored"},{"id":99}]}
            """#)
        }

        let ids = try await makeClient().fetchInstallationIds()
        XCTAssertEqual(ids, [42, 99])
        XCTAssertTrue(seenPath?.contains("/user/installations") == true,
                      "expected call to /user/installations, got \(seenPath ?? "nil")")
    }

    func testFetchInstallationIdsEmpty() async throws {
        MockURLProtocol.handler = { _ in
            MockURLProtocol.json(#"{"total_count":0,"installations":[]}"#)
        }
        let ids = try await makeClient().fetchInstallationIds()
        XCTAssertTrue(ids.isEmpty)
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
