// Stubs105Tests.swift
import XCTest
@testable import SharedKit

/// #105 deletes this file when it replaces these stubs.
final class Stubs105Tests: XCTestCase {
    func testStubsNameTicket105() async throws {
        let record = try StubFixture.record, settings = StubFixture.settings

        await assertStub(105) { _ = try Merge.days(record, record) }
        await assertStub(105) { _ = try Merge.settings(settings, settings) }
    }
}
