// AccountCallsTests.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The account and device calls: what each sends, with App Check, and how
/// the Worker's answers and errors are read.
final class AccountCallsTests: XCTestCase {
    private func key(_ letter: Character = "a") throws -> LinkKey {
        try XCTUnwrap(LinkKey(rawValue: String(repeating: letter, count: 43)))
    }

    private let account = WireAccount(id: 406_387, login: "rmsy", state: .active)

    private func json(_ value: some Encodable) throws -> String {
        try XCTUnwrap(String(data: ContractCoding.wireEncoder().encode(value), encoding: .utf8))
    }

    private func only(_ sent: Calls<URLRequest>) throws -> URLRequest {
        XCTAssertEqual(sent.requests.count, 1)
        return try XCTUnwrap(sent.requests.first)
    }

    func testConnectPostsTheTokenWithAppCheckAndReadsTheKey() async throws {
        let sent = Calls<URLRequest>()
        let answer = ConnectResponse(account: account, linkKey: try key())
        let client = try workerClient(body: try json(answer), sent: sent) { request in
            request.setValue("attested", forHTTPHeaderField: "X-Firebase-AppCheck")
        }

        let response = try await client.connect(ConnectRequest(githubToken: "ghu_1"))

        XCTAssertEqual(response, answer)
        let request = try only(sent)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/accounts/connect")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Firebase-AppCheck"), "attested")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertNil(request.value(forHTTPHeaderField: LogResponse.linkKeysHeader))
        let body = try ContractCoding.decoder().decode(ConnectRequest.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, ConnectRequest(githubToken: "ghu_1"))
    }

    func testRefreshCarriesTheKeyInItsHeaderNotTheURL() async throws {
        let sent = Calls<URLRequest>()
        let client = try workerClient(body: try json(RefreshResponse(account: account)), sent: sent)

        let response = try await client.refresh(account: 406_387, RefreshRequest(githubToken: "ghu_2"),
                                                linkKey: key())

        XCTAssertEqual(response.account, account)
        let request = try only(sent)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/accounts/406387/refresh")
        XCTAssertEqual(request.value(forHTTPHeaderField: LogResponse.linkKeysHeader), try key().rawValue)
    }

    func testRemoveDeletesTheAccountWithItsKey() async throws {
        let sent = Calls<URLRequest>()
        let client = try workerClient(status: 204, body: "", sent: sent)

        try await client.remove(account: 406_387, linkKey: key())

        let request = try only(sent)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/accounts/406387")
        XCTAssertEqual(request.value(forHTTPHeaderField: LogResponse.linkKeysHeader), try key().rawValue)
        XCTAssertNil(request.httpBody)
    }

    func testFinishingARemovalSendsWhenItWasMadeInWholeSeconds() async throws {
        let sent = Calls<URLRequest>()
        let client = try workerClient(status: 204, body: "", sent: sent)

        try await client.remove(account: 406_387, linkKey: key(),
                                removedAt: Date(timeIntervalSince1970: 1_797_350_531.75))

        let request = try only(sent)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.absoluteString,
                       "https://worker.invalid/accounts/406387?removedAt=1797350531")
        XCTAssertEqual(request.value(forHTTPHeaderField: LogResponse.linkKeysHeader), try key().rawValue)
    }

    func testRegisterSendsTheContractsBodyAndReadsEachKeysResult() async throws {
        let sent = Calls<URLRequest>()
        let answer = RegisterResponse(results: [.linked(account), .refused(.badLinkKey)])
        let client = try workerClient(body: try json(answer), sent: sent)
        let registration = RegisterRequest(deviceId: UUID(), pushToken: "abcd", environment: .sandbox,
                                           linkKeys: [try key("a"), try key("b")])

        let response = try await client.register(registration)

        XCTAssertEqual(response, answer)
        let request = try only(sent)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/device/register")
        let body = try ContractCoding.decoder().decode(RegisterRequest.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, registration)
    }

    func testUnregisterDeletesThePushToken() async throws {
        let sent = Calls<URLRequest>()
        let client = try workerClient(status: 204, body: "", sent: sent)

        try await client.unregister(pushToken: "abcd")

        let request = try only(sent)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/device/abcd")
    }

    // MARK: Errors

    func testAContractErrorBecomesItsTypedCode() async throws {
        let client = try workerClient(status: 422, body: #"{"code":"appNotInstalled","message":"no installation"}"#)
        do {
            _ = try await client.connect(ConnectRequest(githubToken: "ghu_1"))
            XCTFail("expected appNotInstalled")
        } catch let error as WorkerError {
            XCTAssertEqual(error.code, .appNotInstalled)
            XCTAssertEqual(error, .worker(ErrorBody(code: .appNotInstalled, message: "no installation"), status: 422))
        }
    }

    func testRateLimitedSaysHowLongToWait() async throws {
        let client = try workerClient(status: 429, body: #"{"code":"rateLimited","retryAfter":60}"#)
        do {
            _ = try await client.register(RegisterRequest(deviceId: UUID(), pushToken: "ab", environment: .production,
                                                          linkKeys: [key()]))
            XCTFail("expected rateLimited")
        } catch let error as WorkerError {
            XCTAssertEqual(error.code, .rateLimited)
            XCTAssertEqual(error.retryAfter, 60)
        }
    }

    func testNoAnswerIsUnreachable() async throws {
        let base = try XCTUnwrap(URL(string: "https://worker.invalid"))
        let client = WorkerClient(baseURL: base, transport: { _ in throw URLError(.notConnectedToInternet) })
        do {
            try await client.unregister(pushToken: "ab")
            XCTFail("expected unreachable")
        } catch let error as WorkerError {
            XCTAssertEqual(error, .unreachable)
            XCTAssertNil(error.code)
        }
    }
}
