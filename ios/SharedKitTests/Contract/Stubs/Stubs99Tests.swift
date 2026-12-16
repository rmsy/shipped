// Stubs99Tests.swift
import XCTest
@testable import SharedKit

/// #99 deletes this file when it replaces these stubs.
final class Stubs99Tests: XCTestCase {
    func testStubsNameTicket99() async throws {
        let client = try StubFixture.client, key = try StubFixture.key

        await assertStub(99) { _ = try PushApplier.apply(userInfo: [:]) }
        await assertStub(99) { try await CatchUp.run() }
        await assertStub(99) { _ = try await client.log(since: nil, linkKeys: [key]) }
        await assertStub(99) {
            try await client.reportState(DeviceStateRequest(deviceId: UUID(), pushMode: .never), linkKeys: [key])
        }
    }
}
