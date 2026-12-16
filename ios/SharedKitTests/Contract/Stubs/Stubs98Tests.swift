// Stubs98Tests.swift
import XCTest
@testable import SharedKit

/// #98 deletes this file when it replaces these stubs.
final class Stubs98Tests: XCTestCase {
    func testStubsNameTicket98() async {
        let input = LockInput(now: StubFixture.now, timeZone: StubFixture.utc,
                              device: DeviceSetup(deviceID: UUID()), appsReadable: true,
                              settings: StubFixture.settings, today: nil,
                              subscription: nil, passUses: [])

        await assertStub(98) { _ = try LockDecision.decide(input) }
        await assertStub(98) { try LockEnforcer.run(.appOpen) }
    }
}
