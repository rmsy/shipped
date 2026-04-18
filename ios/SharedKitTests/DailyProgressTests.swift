// DailyProgressTests.swift
import XCTest
@testable import SharedKit

final class DailyProgressTests: XCTestCase {
    func testIsSameLocalDayTrue() {
        let cal = Calendar(identifier: .gregorian)
        let now = Date()
        let later = cal.date(byAdding: .hour, value: 2, to: now)!
        let p = DailyProgress(date: now)
        XCTAssertTrue(p.isSameLocalDay(as: later, calendar: cal))
    }

    func testIsSameLocalDayFalseAcrossMidnight() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 23, minute: 0))!
        let later = cal.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 1, minute: 0))!
        let p = DailyProgress(date: start)
        XCTAssertFalse(p.isSameLocalDay(as: later, calendar: cal))
    }

    func testResetZeroesCounters() {
        var p = DailyProgress(date: Date(),
                              commits: 3,
                              prsClosed: 2,
                              issuesClosed: 1,
                              unlockedAt: Date())
        p.reset()
        XCTAssertEqual(p.commits, 0)
        XCTAssertEqual(p.prsClosed, 0)
        XCTAssertEqual(p.issuesClosed, 0)
        XCTAssertNil(p.unlockedAt)
    }
}
