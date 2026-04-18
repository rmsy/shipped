// TokenManagerTests.swift
import XCTest
@testable import SharedKit

final class TokenManagerTests: XCTestCase {
    private let workerBaseURL = URL(string: "https://shipped.rmsy.workers.dev")!
    private var exchangeURL: String { "\(workerBaseURL.absoluteString)/oauth/exchange" }
    private var refreshURL: String { "\(workerBaseURL.absoluteString)/oauth/refresh" }

    override func setUp() {
        super.setUp()
        TokenMockURLProtocol.reset()
    }

    override func tearDown() {
        TokenMockURLProtocol.reset()
        super.tearDown()
    }

    private func makeManager(storage: TokenStorage,
                             now: @escaping @Sendable () -> Date = { Date() },
                             proactiveRefreshWindow: TimeInterval = 300) -> TokenManager {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TokenMockURLProtocol.self]
        let session = URLSession(configuration: config)
        return TokenManager(storage: storage,
                            workerBaseURL: workerBaseURL,
                            session: session,
                            now: now,
                            proactiveRefreshWindow: proactiveRefreshWindow)
    }

    // MARK: - Round-trip

    func testStoreLoadRoundTrip() async throws {
        let storage = InMemoryTokenStorage()
        let manager = makeManager(storage: storage)
        let tokens = Tokens(
            accessToken: "a1",
            refreshToken: "r1",
            accessExpiresAt: Date(timeIntervalSince1970: 1_700_000_000),
            refreshExpiresAt: Date(timeIntervalSince1970: 1_705_000_000)
        )
        try await manager.store(tokens)
        let loaded = try await manager.loadTokens()
        XCTAssertEqual(loaded, tokens)
    }

    // MARK: - Proactive refresh

    func testProactiveRefreshOnImminentExpiry() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let storage = InMemoryTokenStorage()
        let manager = makeManager(storage: storage,
                                  now: { fixedNow },
                                  proactiveRefreshWindow: 300)

        // Seed tokens expiring in 60s (< 300s window).
        let seeded = Tokens(
            accessToken: "old-access",
            refreshToken: "old-refresh",
            accessExpiresAt: fixedNow.addingTimeInterval(60),
            refreshExpiresAt: fixedNow.addingTimeInterval(3600)
        )
        try await manager.store(seeded)

        var capturedBody: Data?
        var capturedURL: URL?
        TokenMockURLProtocol.handler = { req in
            capturedURL = req.url
            capturedBody = TokenMockURLProtocol.bodyData(from: req)
            return TokenMockURLProtocol.json(#"""
            {"access_token":"new-access","refresh_token":"new-refresh","expires_in":28800,"refresh_token_expires_in":15724800,"token_type":"bearer"}
            """#)
        }

        let token = try await manager.currentAccessToken()
        XCTAssertEqual(token, "new-access")

        // Persisted state reflects the refreshed tokens.
        let loaded = try await manager.loadTokens()
        let persisted = try XCTUnwrap(loaded)
        XCTAssertEqual(persisted.accessToken, "new-access")
        XCTAssertEqual(persisted.refreshToken, "new-refresh")

        // Worker refresh endpoint hit with JSON body carrying only refresh_token.
        XCTAssertEqual(capturedURL?.absoluteString, refreshURL)
        let body = try XCTUnwrap(capturedBody)
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(json["refresh_token"] as? String, "old-refresh")
        // Worker is responsible for adding client_id/client_secret/grant_type;
        // the device-side body must NOT carry them.
        XCTAssertNil(json["client_id"])
        XCTAssertNil(json["client_secret"])
        XCTAssertNil(json["grant_type"])
    }

    // MARK: - No refresh when fresh

    func testNoRefreshWhenTokenIsFresh() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let storage = InMemoryTokenStorage()
        let manager = makeManager(storage: storage,
                                  now: { fixedNow },
                                  proactiveRefreshWindow: 300)

        let seeded = Tokens(
            accessToken: "fresh-access",
            refreshToken: "r",
            accessExpiresAt: fixedNow.addingTimeInterval(7200), // 2h out
            refreshExpiresAt: nil
        )
        try await manager.store(seeded)

        TokenMockURLProtocol.handler = { _ in
            XCTFail("Should not hit network when token is fresh")
            return TokenMockURLProtocol.json("{}", status: 500)
        }

        let token = try await manager.currentAccessToken()
        XCTAssertEqual(token, "fresh-access")
    }

    // MARK: - forceRefresh

    func testForceRefreshAlwaysRefreshes() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let storage = InMemoryTokenStorage()
        let manager = makeManager(storage: storage,
                                  now: { fixedNow },
                                  proactiveRefreshWindow: 300)

        let seeded = Tokens(
            accessToken: "fresh-access",
            refreshToken: "old-refresh",
            accessExpiresAt: fixedNow.addingTimeInterval(7200),
            refreshExpiresAt: nil
        )
        try await manager.store(seeded)

        var hits = 0
        TokenMockURLProtocol.handler = { _ in
            hits += 1
            return TokenMockURLProtocol.json(#"""
            {"access_token":"rotated-access","refresh_token":"rotated-refresh","expires_in":28800,"token_type":"bearer"}
            """#)
        }

        let refreshed = try await manager.forceRefresh()
        XCTAssertEqual(refreshed, "rotated-access")
        XCTAssertEqual(hits, 1)

        let loaded = try await manager.loadTokens()
        let persisted = try XCTUnwrap(loaded)
        XCTAssertEqual(persisted.accessToken, "rotated-access")
        XCTAssertEqual(persisted.refreshToken, "rotated-refresh")
    }

    // MARK: - Failure surface

    func testRefreshFailureSurfaces() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let storage = InMemoryTokenStorage()
        let manager = makeManager(storage: storage,
                                  now: { fixedNow },
                                  proactiveRefreshWindow: 300)

        try await manager.store(Tokens(
            accessToken: "a",
            refreshToken: "r",
            accessExpiresAt: fixedNow.addingTimeInterval(60),
            refreshExpiresAt: nil
        ))

        TokenMockURLProtocol.handler = { _ in
            TokenMockURLProtocol.json(#"{"error":"bad_refresh_token"}"#, status: 401)
        }

        do {
            _ = try await manager.currentAccessToken()
            XCTFail("expected TokenManagerError.tokenRequestFailed")
        } catch let TokenManagerError.tokenRequestFailed(status, body) {
            XCTAssertEqual(status, 401)
            XCTAssertEqual(body, #"{"error":"bad_refresh_token"}"#)
        }
    }

    // MARK: - clear()

    func testClearEmptiesStorage() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let storage = InMemoryTokenStorage()
        let manager = makeManager(storage: storage,
                                  now: { fixedNow })
        try await manager.store(Tokens(
            accessToken: "a",
            refreshToken: "r",
            accessExpiresAt: fixedNow.addingTimeInterval(7200),
            refreshExpiresAt: nil
        ))

        try await manager.clear()
        let loaded = try await manager.loadTokens()
        XCTAssertNil(loaded)

        do {
            _ = try await manager.currentAccessToken()
            XCTFail("expected TokenManagerError.notSignedIn")
        } catch TokenManagerError.notSignedIn {
            // expected
        }
    }

    // MARK: - exchangeCode

    func testExchangeCodeCarriesVerifierAndPersists() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let storage = InMemoryTokenStorage()
        let manager = makeManager(storage: storage,
                                  now: { fixedNow })

        var capturedBody: Data?
        var capturedURL: URL?
        TokenMockURLProtocol.handler = { req in
            capturedURL = req.url
            capturedBody = TokenMockURLProtocol.bodyData(from: req)
            return TokenMockURLProtocol.json(#"""
            {"access_token":"access-1","refresh_token":"refresh-1","expires_in":28800,"refresh_token_expires_in":15724800,"token_type":"bearer"}
            """#)
        }

        let tokens = try await manager.exchangeCode(
            code: "c",
            codeVerifier: "v",
            redirectURI: "shipped://oauth-callback"
        )
        XCTAssertEqual(tokens.accessToken, "access-1")
        XCTAssertEqual(tokens.refreshToken, "refresh-1")

        XCTAssertEqual(capturedURL?.absoluteString, exchangeURL)
        let body = try XCTUnwrap(capturedBody)
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(json["code"] as? String, "c")
        XCTAssertEqual(json["code_verifier"] as? String, "v")
        XCTAssertEqual(json["redirect_uri"] as? String, "shipped://oauth-callback")
        // Worker adds client_id/client_secret before forwarding to GitHub —
        // the device never sends them.
        XCTAssertNil(json["client_id"])
        XCTAssertNil(json["client_secret"])
        XCTAssertNil(json["grant_type"])

        // Persisted.
        let loaded = try await manager.loadTokens()
        let persisted = try XCTUnwrap(loaded)
        XCTAssertEqual(persisted.accessToken, "access-1")
        XCTAssertEqual(persisted.refreshToken, "refresh-1")
    }
}

// MARK: - TokenMockURLProtocol

/// Dedicated URLProtocol for `TokenManagerTests` so it does not collide with
/// `MockURLProtocol` in `ReconcilerTests.swift`.
final class TokenMockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Data, HTTPURLResponse))?

    static func reset() { handler = nil }

    static func json(_ body: String, status: Int = 200) -> (Data, HTTPURLResponse) {
        let data = body.data(using: .utf8)!
        let resp = HTTPURLResponse(
            url: URL(string: "https://github.com/login/oauth/access_token")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (data, resp)
    }

    /// URLSession strips `httpBody` when handing a request to a URLProtocol
    /// and makes it available via `httpBodyStream` instead. Drain that stream.
    static func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let handler = TokenMockURLProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: NSError(domain: "mock", code: -1))
            return
        }
        let (data, response) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
