// DailyProgressTests.swift
import XCTest
@testable import SharedKit

final class DailyProgressTests: XCTestCase {
    func testResetAnchorsDateAndZeroesCounters() {
        let boundary = Date(timeIntervalSince1970: 1_700_000_000)
        var p = DailyProgress(date: Date(),
                              commits: 3,
                              prsClosed: 2,
                              issuesClosed: 1,
                              unlockedAt: Date())
        p.reset(at: boundary)
        XCTAssertEqual(p.date, boundary)
        XCTAssertEqual(p.commits, 0)
        XCTAssertEqual(p.prsClosed, 0)
        XCTAssertEqual(p.issuesClosed, 0)
        XCTAssertNil(p.unlockedAt)
    }
}
