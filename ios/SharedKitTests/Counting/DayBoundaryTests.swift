// DayBoundaryTests.swift
import XCTest
@testable import SharedKit

final class DayBoundaryTests: XCTestCase {
    private func dayEnd(_ hour: Int, _ minute: Int = 0) throws -> DayEnd {
        try XCTUnwrap(DayEnd(minutesAfterMidnight: hour * 60 + minute))
    }

    private func assertDay(_ iso: String, is expected: String, dayEnd: DayEnd = .fourAM,
                           in zone: TimeZone, file: StaticString = #filePath, line: UInt = #line) throws {
        let interval = try DayBoundary.day(containing: try Counting.time(iso), dayEnd: dayEnd, timeZone: zone)
        XCTAssertEqual(interval.day.rawValue, expected, iso, file: file, line: line)
    }

    private func interval(_ day: String, dayEnd: DayEnd = .fourAM, in zone: TimeZone) throws -> DayInterval {
        try DayBoundary.interval(of: try Counting.day(day), dayEnd: dayEnd, timeZone: zone)
    }

    // MARK: The day end

    func testThreeFiftyNineIsYesterdayAndFourIsToday() throws {
        let chicago = try Counting.chicago()
        // 3:59 AM and 4:00 AM CST on December 16.
        try assertDay("2026-12-16T09:59:00Z", is: "2026-12-15", in: chicago)
        try assertDay("2026-12-16T09:59:59Z", is: "2026-12-15", in: chicago)
        try assertDay("2026-12-16T10:00:00Z", is: "2026-12-16", in: chicago)

        let interval = try DayBoundary.day(containing: try Counting.time("2026-12-16T09:59:00Z"),
                                           dayEnd: .fourAM, timeZone: chicago)
        XCTAssertEqual(interval.start, try Counting.time("2026-12-15T10:00:00Z"))
        XCTAssertEqual(interval.end, try Counting.time("2026-12-16T10:00:00Z"))
    }

    func testIntervalOfADayMatchesTheDayContainingItsStart() throws {
        let chicago = try Counting.chicago()
        let interval = try self.interval("2026-12-15", in: chicago)
        XCTAssertEqual(try DayBoundary.day(containing: interval.start, dayEnd: .fourAM, timeZone: chicago),
                       interval)
        XCTAssertTrue(interval.contains(interval.start))
        XCTAssertFalse(interval.contains(interval.end))
    }

    func testAMidnightDayEndStartsTheDayOnItsDate() throws {
        let chicago = try Counting.chicago()
        try assertDay("2026-12-16T05:59:59Z", is: "2026-12-15", dayEnd: try dayEnd(0), in: chicago)
        try assertDay("2026-12-16T06:00:00Z", is: "2026-12-16", dayEnd: try dayEnd(0), in: chicago)
    }

    // MARK: Daylight saving

    func testSpringForwardDayIsTwentyThreeHours() throws {
        let chicago = try Counting.chicago()
        // Clocks jump from 2:00 to 3:00 AM on March 14, 2027.
        let interval = try self.interval("2027-03-13", in: chicago)
        XCTAssertEqual(interval.start, try Counting.time("2027-03-13T10:00:00Z"))
        XCTAssertEqual(interval.end, try Counting.time("2027-03-14T09:00:00Z"))
        XCTAssertEqual(interval.end.timeIntervalSince(interval.start), 23 * 3600)
        try assertDay("2027-03-14T08:59:59Z", is: "2027-03-13", in: chicago)
        try assertDay("2027-03-14T09:00:00Z", is: "2027-03-14", in: chicago)
    }

    func testFallBackDayIsTwentyFiveHours() throws {
        let chicago = try Counting.chicago()
        // Clocks fall back from 2:00 to 1:00 AM on November 7, 2027.
        let interval = try self.interval("2027-11-06", in: chicago)
        XCTAssertEqual(interval.start, try Counting.time("2027-11-06T09:00:00Z"))
        XCTAssertEqual(interval.end, try Counting.time("2027-11-07T10:00:00Z"))
        XCTAssertEqual(interval.end.timeIntervalSince(interval.start), 25 * 3600)
        // 1:30 AM CDT and 1:30 AM CST are both still November 6's day.
        try assertDay("2027-11-07T06:30:00Z", is: "2027-11-06", in: chicago)
        try assertDay("2027-11-07T07:30:00Z", is: "2027-11-06", in: chicago)
        try assertDay("2027-11-07T10:00:00Z", is: "2027-11-07", in: chicago)
    }

    func testADayEndTheClockSkipsHappensAtTheJump() throws {
        let chicago = try Counting.chicago()
        let halfPastTwo = try dayEnd(2, 30)
        // 2:30 AM doesn't exist on March 14, 2027: the day ends when 2:00
        // CST becomes 3:00 CDT, 08:00 UTC.
        let skipped = try interval("2027-03-13", dayEnd: halfPastTwo, in: chicago)
        XCTAssertEqual(skipped.start, try Counting.time("2027-03-13T08:30:00Z"))
        XCTAssertEqual(skipped.end, try Counting.time("2027-03-14T08:00:00Z"))
        try assertDay("2027-03-14T07:59:59Z", is: "2027-03-13", dayEnd: halfPastTwo, in: chicago)
        try assertDay("2027-03-14T08:00:00Z", is: "2027-03-14", dayEnd: halfPastTwo, in: chicago)

        let next = try interval("2027-03-14", dayEnd: halfPastTwo, in: chicago)
        XCTAssertEqual(next.start, skipped.end)
        XCTAssertEqual(next.end, try Counting.time("2027-03-15T07:30:00Z"))
    }

    func testADayEndTheClockShowsTwiceHappensTheFirstTime() throws {
        let chicago = try Counting.chicago()
        let halfPastOne = try dayEnd(1, 30)
        // 1:30 AM happens at 06:30 UTC (CDT) and again at 07:30 UTC (CST).
        let interval = try self.interval("2027-11-07", dayEnd: halfPastOne, in: chicago)
        XCTAssertEqual(interval.start, try Counting.time("2027-11-07T06:30:00Z"))
        try assertDay("2027-11-07T06:29:59Z", is: "2027-11-06", dayEnd: halfPastOne, in: chicago)
        try assertDay("2027-11-07T06:30:00Z", is: "2027-11-07", dayEnd: halfPastOne, in: chicago)
        // 1:15 AM the second time is after the day ended.
        try assertDay("2027-11-07T07:15:00Z", is: "2027-11-07", dayEnd: halfPastOne, in: chicago)
    }

    // MARK: Time zones

    func testAZoneChangeWorksTheDayOutAgain() throws {
        let instant = try Counting.time("2026-12-16T08:00:00Z")
        // 2:00 AM in Chicago, before the day end: still December 15.
        let chicago = try DayBoundary.day(containing: instant, dayEnd: .fourAM, timeZone: try Counting.chicago())
        XCTAssertEqual(chicago.day.rawValue, "2026-12-15")
        // The phone lands in Tokyo, where it is 5:00 PM on December 16.
        let tokyo = try DayBoundary.day(containing: instant, dayEnd: .fourAM,
                                        timeZone: try Counting.zone("Asia/Tokyo"))
        XCTAssertEqual(tokyo.day.rawValue, "2026-12-16")
        XCTAssertEqual(tokyo.start, try Counting.time("2026-12-15T19:00:00Z"))
        XCTAssertEqual(tokyo.end, try Counting.time("2026-12-16T19:00:00Z"))
    }

    /// Across a year, in zones with odd offsets and changes at midnight,
    /// every time falls in its own day, and each day ends where the next
    /// starts.
    func testDaysTileTheYearInEveryZone() throws {
        let zones = ["America/Chicago", "Europe/London", "Australia/Lord_Howe", "America/Santiago",
                     "Asia/Kolkata", "Pacific/Chatham", "UTC"]
        let ends = [try dayEnd(0), try dayEnd(1, 30), try dayEnd(2, 30), DayEnd.fourAM]
        let from = try Counting.time("2027-01-01T00:00:00Z").timeIntervalSince1970
        for identifier in zones {
            let zone = try Counting.zone(identifier)
            for end in ends {
                var seconds = from
                while seconds < from + 366 * 86_400 {
                    let time = Date(timeIntervalSince1970: seconds)
                    let interval = try DayBoundary.day(containing: time, dayEnd: end, timeZone: zone)
                    XCTAssertTrue(interval.contains(time), "\(identifier) \(time)")
                    XCTAssertEqual(try DayBoundary.interval(of: interval.day, dayEnd: end, timeZone: zone),
                                   interval, "\(identifier) \(time)")
                    let next = try XCTUnwrap(interval.day.adding(days: 1))
                    XCTAssertEqual(try DayBoundary.interval(of: next, dayEnd: end, timeZone: zone).start,
                                   interval.end, "\(identifier) \(time)")
                    seconds += 7 * 3600 + 13 * 60
                }
            }
        }
    }

    // MARK: Days

    func testAddingDaysCrossesMonthsYearsAndLeapDays() throws {
        XCTAssertEqual(try Counting.day("2028-02-28").adding(days: 1), try Counting.day("2028-02-29"))
        XCTAssertEqual(try Counting.day("2027-02-28").adding(days: 1), try Counting.day("2027-03-01"))
        XCTAssertEqual(try Counting.day("2026-12-31").adding(days: 1), try Counting.day("2027-01-01"))
        XCTAssertEqual(try Counting.day("2027-01-01").adding(days: -1), try Counting.day("2026-12-31"))
        XCTAssertEqual(try Counting.day("1970-01-01").dayNumber, 0)
        XCTAssertEqual(try Counting.day("0001-01-01").dayNumber, -719_162)
        XCTAssertEqual(try Counting.day("9999-12-31").dayNumber, 2_932_896)
        XCTAssertNil(try Counting.day("0001-01-01").adding(days: -1))
        XCTAssertNil(try Counting.day("9999-12-31").adding(days: 1))
    }

    func testWeekdays() throws {
        XCTAssertEqual(try Counting.day("2026-12-16").weekday, .wednesday)
        XCTAssertEqual(try Counting.day("2026-12-19").weekday, .saturday)
        XCTAssertEqual(try Counting.day("2026-12-20").weekday, .sunday)
        XCTAssertEqual(try Counting.day("2026-12-21").weekday, .monday)
        XCTAssertEqual(try Counting.day("1969-12-31").weekday, .wednesday)
    }

    func testATimeOutsideTheCalendarThrows() throws {
        // About the year 33,658.
        let far = Date(timeIntervalSince1970: 1e12)
        let utc = try Counting.zone("UTC")
        XCTAssertThrowsError(try DayBoundary.day(containing: far, dayEnd: .fourAM, timeZone: utc))
        // Too far to fit in an Int: throws rather than traps.
        for seconds in [1e300, -1e300, .infinity, .nan] {
            XCTAssertThrowsError(try DayBoundary.day(containing: Date(timeIntervalSince1970: seconds),
                                                     dayEnd: .fourAM, timeZone: utc))
        }
        // Noon UTC on 0001-01-01, the first day there is.
        let noon = Date(timeIntervalSince1970: -719_162 * 86_400 + 43_200)
        let first = try DayBoundary.day(containing: noon, dayEnd: .fourAM, timeZone: utc)
        XCTAssertEqual(first.day.rawValue, "0001-01-01")
    }
}
