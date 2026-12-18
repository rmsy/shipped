// SecretsTests.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The security review (#132, docs/findings/security.md): a link key lives
/// in the shared keychain and nowhere else on the device, and never travels
/// in a URL, which crash and network reports record. How each item is
/// written to the keychain is in `KeychainTests`.
final class SecretsTests: IngestTestCase {
    private var keys: FakeLinkKeys!
    private var keyText: String { String(repeating: "s", count: 43) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        keys = FakeLinkKeys([Counting.isaac: try key("s")])
        try store.update(.deviceSetup) { $0.pushToken = "aaaa" }
    }

    /// Every file the shared store wrote, as text.
    private func storedText() throws -> String {
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? []
        return try files.filter { !$0.hasDirectoryPath }
            .map { String(decoding: try Data(contentsOf: $0), as: UTF8.self) }
            .joined(separator: "\n")
    }

    func testRegisteringKeepsNoLinkKeyOutsideTheKeychain() async throws {
        let sent = Calls<RegisterRequest>()
        let registration = DeviceRegistration(register: { request in
            sent.record(request)
            return RegisterResponse(results: [.linked(WireAccount(id: Counting.isaac, login: "user406387",
                                                                  state: .active))])
        }, unregister: { _ in }, keys: keys, store: store)
        var state = RegistrationState()

        let outcome = await registration.run(.changed, environment: .production, state: &state,
                                             now: try Counting.time("2026-12-18T12:00:00Z"))

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(sent.requests.first?.linkKeys.map(\.rawValue), [keyText], "the Worker is sent the key")
        let kept = try XCTUnwrap(String(data: JSONEncoder().encode(state), encoding: .utf8))
        XCTAssertFalse(kept.contains(keyText), "the registration state the app keeps holds only a hash")
        XCTAssertFalse(try storedText().contains(keyText), "the shared store, synced or not, holds no key")
    }

    func testNoWorkerCallPutsALinkKeyInItsURL() async throws {
        let requests = Calls<URLRequest>()
        let client = try workerClient(sent: requests)
        let key = try key("s")

        _ = try? await client.connect(ConnectRequest(githubToken: "ghu_token"))
        _ = try? await client.log(since: nil, linkKeys: [key])
        _ = try? await client.refresh(account: Counting.isaac, RefreshRequest(githubToken: "ghu_token"), linkKey: key)
        _ = try? await client.remove(account: Counting.isaac, linkKey: key)
        _ = try? await client.reportState(DeviceStateRequest(deviceId: UUID(), pushMode: .never), linkKeys: [key])
        _ = try? await client.register(RegisterRequest(deviceId: UUID(), pushToken: "aaaa", environment: .production,
                                                       linkKeys: [key]))

        XCTAssertEqual(requests.requests.count, 6)
        for request in requests.requests {
            let url = try XCTUnwrap(request.url?.absoluteString)
            XCTAssertFalse(url.contains(keyText), "\(request.httpMethod ?? "") \(url)")
            XCTAssertFalse(url.contains("ghu_token"), "\(request.httpMethod ?? "") \(url)")
        }
    }
}
