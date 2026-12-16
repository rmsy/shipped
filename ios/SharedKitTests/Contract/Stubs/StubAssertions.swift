// StubAssertions.swift
import XCTest
@testable import SharedKit

// Every stub #86 left throws `NotImplemented` naming the ticket that fills it in.
// Each ticket's stubs are checked in their own file here, `Stubs<ticket>Tests.swift`,
// and a ticket deletes that file when it replaces its stubs. One file per ticket
// keeps parallel tickets from conflicting over a shared list.

extension XCTestCase {
    /// Asserts that `call` throws `NotImplemented` naming `ticket`.
    func assertStub(_ ticket: Int, file: StaticString = #filePath, line: UInt = #line,
                    _ call: () async throws -> Void) async {
        do {
            try await call()
            XCTFail("expected NotImplemented(#\(ticket))", file: file, line: line)
        } catch let error as NotImplemented {
            XCTAssertEqual(error.ticket, ticket, file: file, line: line)
            XCTAssertTrue(error.description.contains("#\(ticket)"), file: file, line: line)
        } catch {
            XCTFail("unexpected \(error)", file: file, line: line)
        }
    }
}

/// Inputs the stub tests share.
enum StubFixture {
    static let now = Date(timeIntervalSince1970: 1_797_350_531)
    static let utc = TimeZone(identifier: "UTC") ?? .current
    static var settings: UserSettings { .initial }

    static var record: DayRecord {
        get throws { DayRecord(day: try XCTUnwrap(DayKey(rawValue: "2026-12-15"))) }
    }

    static var key: LinkKey {
        get throws { try XCTUnwrap(LinkKey(rawValue: String(repeating: "a", count: 43))) }
    }

    static var client: WorkerClient {
        get throws { WorkerClient(baseURL: try XCTUnwrap(URL(string: "https://worker.invalid"))) }
    }
}
