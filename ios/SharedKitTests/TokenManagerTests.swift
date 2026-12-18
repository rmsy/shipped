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
        } catch let TokenManagerError.tokenRequestFailed(status, summary) {
            XCTAssertEqual(status, 401)
            XCTAssertEqual(summary, #"{error="bad_refresh_token"}"#)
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

    // MARK: - No token in an error

    /// A success body the app can't decode still holds live tokens: the error
    /// names their keys and lengths, never their values.
    func testUndecodableTokenResponseKeepsTokensOutOfTheError() async throws {
        let manager = makeManager(storage: InMemoryTokenStorage())
        TokenMockURLProtocol.handler = { _ in
            TokenMockURLProtocol.json(#"""
            {"access_token":"ghu_secretAccess","refresh_token":"ghr_secretRefresh","expires_in":"soon"}
            """#)
        }

        do {
            _ = try await manager.exchangeCode(code: "c", codeVerifier: "v",
                                               redirectURI: "shipped://oauth-callback")
            XCTFail("expected TokenManagerError.invalidResponse")
        } catch let error as TokenManagerError {
            XCTAssertEqual(error, .invalidResponse(
                summary: "{access_token=<16ch>, expires_in=<4ch>, refresh_token=<17ch>}"
            ))
        }
    }

    /// A failed request's body is summarised the same way, whatever it holds.
    func testFailedRequestKeepsTokensOutOfTheError() async throws {
        let manager = makeManager(storage: InMemoryTokenStorage())
        TokenMockURLProtocol.handler = { _ in
            TokenMockURLProtocol.json(#"""
            {"error":"github_upstream","code":"c0de","access_token":"ghu_secretAccess","issues":[{"path":["refresh_token"]}]}
            """#, status: 502)
        }

        do {
            _ = try await manager.exchangeCode(code: "c", codeVerifier: "v",
                                               redirectURI: "shipped://oauth-callback")
            XCTFail("expected TokenManagerError.tokenRequestFailed")
        } catch let error as TokenManagerError {
            XCTAssertEqual(error, .tokenRequestFailed(
                status: 502,
                summary: #"{access_token=<16ch>, code=<4ch>, error="github_upstream", issues=<hidden>}"#
            ))
        }
    }

    /// The Worker's own errors come in the contract's error body, which the
    /// summary shows in full, so an App Check refusal reads as one.
    func testWorkerErrorShowsItsCodeAndMessage() async throws {
        let manager = makeManager(storage: InMemoryTokenStorage())
        TokenMockURLProtocol.handler = { _ in
            TokenMockURLProtocol.json(#"{"code":"appCheckFailed","message":"missing"}"#, status: 401)
        }

        do {
            _ = try await manager.exchangeCode(code: "c", codeVerifier: "v",
                                               redirectURI: "shipped://oauth-callback")
            XCTFail("expected TokenManagerError.tokenRequestFailed")
        } catch let error as TokenManagerError {
            XCTAssertEqual(error, .tokenRequestFailed(
                status: 401,
                summary: #"{code="appCheckFailed", message="missing"}"#
            ))
        }
    }

    // MARK: - summary(of:)

    /// GitHub answers form-encoded when it doesn't honour `Accept`.
    func testSummaryOfANonObjectShowsOnlyTheSize() {
        let formEncoded = Data("access_token=ghu_secretAccess&scope=&token_type=bearer".utf8)
        XCTAssertEqual(TokenManager.summary(of: formEncoded), "<54 bytes, not a JSON object>")
        XCTAssertEqual(TokenManager.summary(of: Data(#"["ghu_secretAccess"]"#.utf8)),
                       "<20 bytes, not a JSON object>")
    }

    func testSummaryOfAnEmptyBodyIsNil() {
        XCTAssertNil(TokenManager.summary(of: Data()))
    }

    func testSummaryShowsGitHubsErrorFields() {
        let body = Data(#"""
        {"error":"bad_verification_code","error_description":"The code passed is incorrect or expired.","error_uri":"https://docs.github.com"}
        """#.utf8)
        XCTAssertEqual(
            TokenManager.summary(of: body),
            #"{error="bad_verification_code", error_description="The code passed is incorrect or expired.", error_uri="https://docs.github.com"}"#
        )
    }

    func testSummaryShowsTheContractsErrorBody() {
        XCTAssertEqual(TokenManager.summary(of: Data(#"{"code":"invalidRequest","message":"body"}"#.utf8)),
                       #"{code="invalidRequest", message="body"}"#)
        XCTAssertEqual(TokenManager.summary(of: Data(#"{"code":"githubUnreachable"}"#.utf8)),
                       #"{code="githubUnreachable"}"#)
        XCTAssertEqual(TokenManager.summary(of: Data(#"{"code":"rateLimited","retryAfter":30}"#.utf8)),
                       #"{code="rateLimited", retryAfter=30}"#)
    }

    /// A `code` that isn't one of the contract's could be an authorization
    /// code, so it stays hidden, and so does the rest of the body.
    func testSummaryHidesACodeThatIsNotAContractCode() {
        XCTAssertEqual(TokenManager.summary(of: Data(#"{"code":"0123456789abcdef0123","message":"m"}"#.utf8)),
                       "{code=<20ch>, message=<1ch>}")
    }

    /// A contract code beside any other key isn't the contract's error body:
    /// it shows only what a body from GitHub would.
    func testSummaryHidesAContractCodeBesideOtherKeys() {
        XCTAssertEqual(
            TokenManager.summary(of: Data(#"{"code":"internal","message":"m","access_token":"ghu_secretAccess"}"#.utf8)),
            "{access_token=<16ch>, code=<8ch>, message=<1ch>}"
        )
        XCTAssertEqual(
            TokenManager.summary(of: Data(#"{"code":"internal","error":"bad_verification_code"}"#.utf8)),
            #"{code=<8ch>, error="bad_verification_code"}"#
        )
    }

    /// A key sent twice shows only the copy that decoded as `ErrorBody`.
    func testSummaryOfARepeatedCodeShowsOnlyAContractCode() {
        let summary = TokenManager.summary(of: Data(#"{"code":"internal","code":"0123456789abcdef0123"}"#.utf8))
        XCTAssertFalse(summary?.contains("0123456789abcdef0123") ?? true, summary ?? "nil")
    }

    /// A contract body whose fields have the wrong types doesn't decode as
    /// `ErrorBody`, so its values stay hidden.
    func testSummaryHidesAContractBodyOfTheWrongShape() {
        XCTAssertEqual(TokenManager.summary(of: Data(#"{"code":"internal","message":["m"]}"#.utf8)),
                       "{code=<8ch>, message=<hidden>}")
        XCTAssertEqual(TokenManager.summary(of: Data(#"{"message":"m"}"#.utf8)),
                       "{message=<1ch>}")
    }

    // MARK: - Request log

    func testRequestLogShowsOnlyTheRedirectURI() {
        let exchange = ["code": "c0de", "code_verifier": "verifier", "redirect_uri": "shipped://oauth-callback"]
        XCTAssertEqual(
            TokenManager.fields(exchange, showing: TokenManager.loggableRequestKeys),
            #"{code=<4ch>, code_verifier=<8ch>, redirect_uri="shipped://oauth-callback"}"#
        )
        XCTAssertEqual(
            TokenManager.fields(["refresh_token": "ghr_secretRefresh"], showing: TokenManager.loggableRequestKeys),
            "{refresh_token=<17ch>}"
        )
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
