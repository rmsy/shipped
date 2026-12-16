// Stubs103Tests.swift
import XCTest
@testable import SharedKit

/// #103 deletes this file when it replaces these stubs.
final class Stubs103Tests: XCTestCase {
    func testStubsNameTicket103() async {
        await assertStub(103) { _ = try await GitHubHistory.repoCatalog(token: "t") }
    }
}
