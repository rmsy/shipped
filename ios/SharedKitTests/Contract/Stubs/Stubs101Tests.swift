// Stubs101Tests.swift
import XCTest
@testable import SharedKit

/// #101 deletes this file when it replaces these stubs.
final class Stubs101Tests: XCTestCase {
    func testStubsNameTicket101() async {
        await assertStub(101) {
            _ = try PassRules.availability(uses: [], now: StubFixture.now, dayEnd: .fourAM,
                                           timeZone: StubFixture.utc)
        }
    }
}
