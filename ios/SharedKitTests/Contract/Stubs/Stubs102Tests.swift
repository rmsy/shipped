// Stubs102Tests.swift
import XCTest
@testable import SharedKit

/// #102 deletes this file when it replaces these stubs.
final class Stubs102Tests: XCTestCase {
    func testStubsNameTicket102() async throws {
        let client = try StubFixture.client, key = try StubFixture.key

        await assertStub(102) { _ = try await client.connect(ConnectRequest(githubToken: "t")) }
        await assertStub(102) { _ = try await client.refresh(account: 1, RefreshRequest(githubToken: "t"), linkKey: key) }
        await assertStub(102) { try await client.remove(account: 1, linkKey: key) }
        await assertStub(102) {
            _ = try await client.register(RegisterRequest(deviceId: UUID(), pushToken: "ab",
                                                          environment: .sandbox, linkKeys: [key]))
        }
        await assertStub(102) { try await client.unregister(pushToken: "ab") }
        await assertStub(102) { _ = try LinkKeyStore().key(for: 1) }
        await assertStub(102) { _ = try LinkKeyStore().allKeys() }
        await assertStub(102) { try LinkKeyStore().save(key, for: 1) }
        await assertStub(102) { try LinkKeyStore().delete(for: 1) }
    }
}
