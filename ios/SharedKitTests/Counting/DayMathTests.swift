// DayMathTests.swift
import XCTest
@testable import SharedKit

final class DayMathTests: XCTestCase {
    private func day(_ raw: String) throws -> DayKey { try Counting.day(raw) }

    // MARK: Day numbers

    func testDayNumbersCountFromNineteenSeventy() throws {
        XCTAssertEqual(try day("1970-01-01").dayNumber, 0)
        XCTAssertEqual(try day("1969-12-31").dayNumber, -1)
        XCTAssertEqual(try day("2026-12-16").dayNumber, 20_803)
        XCTAssertEqual(try day("2024-02-29").dayNumber, 19_782)
        XCTAssertEqual(try day("2000-02-29").dayNumber, 11_016)
        XCTAssertEqual(try day("2100-03-01").dayNumber, 47_541)
    }

    func testTheFirstAndLastDaysHaveNumbersAndNothingPastThem() throws {
        XCTAssertEqual(try day("0001-01-01").dayNumber, -719_162)
        XCTAssertEqual(try day("9999-12-31").dayNumber, 2_932_896)
        XCTAssertEqual(DayKey(dayNumber: -719_162), try day("0001-01-01"))
        XCTAssertEqual(DayKey(dayNumber: 2_932_896), try day("9999-12-31"))
        XCTAssertNil(DayKey(dayNumber: -719_163))
        XCTAssertNil(DayKey(dayNumber: 2_932_897))
    }

    func testEveryNumberRoundTrips() throws {
        for number in stride(from: -719_162, through: 2_932_896, by: 997) {
            let key = try XCTUnwrap(DayKey(dayNumber: number))
            XCTAssertEqual(key.dayNumber, number)
        }
    }

    // MARK: Adding days

    func testAddingDaysCrossesMonthsYearsAndLeapDays() throws {
        XCTAssertEqual(try day("2024-02-28").adding(days: 1), try day("2024-02-29"))
        XCTAssertEqual(try day("2028-02-28").adding(days: 1), try day("2028-02-29"))
        XCTAssertEqual(try day("2027-02-28").adding(days: 1), try day("2027-03-01"))
        XCTAssertEqual(try day("2000-02-28").adding(days: 1), try day("2000-02-29"))
        XCTAssertEqual(try day("2100-02-28").adding(days: 1), try day("2100-03-01"))
        XCTAssertEqual(try day("2025-03-01").adding(days: -1), try day("2025-02-28"))
        XCTAssertEqual(try day("2026-12-31").adding(days: 1), try day("2027-01-01"))
        XCTAssertEqual(try day("2027-01-01").adding(days: -1), try day("2026-12-31"))
        XCTAssertEqual(try day("2026-12-16").adding(days: 0), try day("2026-12-16"))
        XCTAssertEqual(try day("2026-12-16").adding(days: 366), try day("2027-12-17"))
    }

    func testAddingPastTheCalendarsEndsIsNil() throws {
        XCTAssertNil(try day("0001-01-01").adding(days: -1))
        XCTAssertNil(try day("9999-12-31").adding(days: 1))
        XCTAssertEqual(try day("0001-01-02").adding(days: -1), try day("0001-01-01"))
        XCTAssertEqual(try day("9999-12-30").adding(days: 1), try day("9999-12-31"))
    }

    /// Matches Foundation's Gregorian calendar since 1583, when it stops
    /// using the Julian calendar.
    func testAddingMatchesFoundation() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try Counting.zone("UTC")
        let start = try day("1583-01-01")
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 1583, month: 1, day: 1, hour: 12)))
        for offset in stride(from: 0, through: 3_000_000, by: 4_999) {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: noon))
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
            let expected = try XCTUnwrap(DayKey(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0))
            let key = try XCTUnwrap(start.adding(days: offset))
            XCTAssertEqual(key, expected)
            XCTAssertEqual(key.weekday, Weekday(calendarWeekday: parts.weekday ?? 0))
        }
    }

    func testDaysBetween() throws {
        XCTAssertEqual(try day("2026-12-16").days(to: day("2026-12-16")), 0)
        XCTAssertEqual(try day("2026-12-16").days(to: day("2027-01-01")), 16)
        XCTAssertEqual(try day("2027-01-01").days(to: day("2026-12-16")), -16)
        XCTAssertEqual(try day("2024-02-28").days(to: day("2024-03-01")), 2)
        XCTAssertEqual(try day("2023-02-28").days(to: day("2023-03-01")), 1)
        XCTAssertEqual(try day("0001-01-01").days(to: day("9999-12-31")), 3_652_058)
    }

    // MARK: Weekdays

    func testWeekdays() throws {
        XCTAssertEqual(try day("1970-01-01").weekday, .thursday)
        XCTAssertEqual(try day("1969-12-31").weekday, .wednesday)
        XCTAssertEqual(try day("2026-12-14").weekday, .monday)
        XCTAssertEqual(try day("2026-12-16").weekday, .wednesday)
        XCTAssertEqual(try day("2026-12-19").weekday, .saturday)
        XCTAssertEqual(try day("2026-12-20").weekday, .sunday)
        XCTAssertEqual(try day("2000-02-29").weekday, .tuesday)
        XCTAssertEqual(try day("0001-01-01").weekday, .monday)
        XCTAssertEqual(try day("9999-12-31").weekday, .friday)
    }

    func testCalendarWeekdayNumbersStartOnSunday() {
        XCTAssertEqual(Weekday(calendarWeekday: 1), .sunday)
        XCTAssertEqual(Weekday(calendarWeekday: 2), .monday)
        XCTAssertEqual(Weekday(calendarWeekday: 7), .saturday)
        XCTAssertNil(Weekday(calendarWeekday: 0))
        XCTAssertNil(Weekday(calendarWeekday: 8))
    }

    func testDaysAfterAWeekday() {
        XCTAssertEqual(Weekday.monday.days(after: .monday), 0)
        XCTAssertEqual(Weekday.wednesday.days(after: .monday), 2)
        XCTAssertEqual(Weekday.sunday.days(after: .monday), 6)
        XCTAssertEqual(Weekday.monday.days(after: .sunday), 1)
        XCTAssertEqual(Weekday.saturday.days(after: .sunday), 6)
    }

    // MARK: Weeks

    func testWeekStartOnMondayAndOnSunday() throws {
        let wednesday = try day("2026-12-16")
        XCTAssertEqual(wednesday.weekStart(firstWeekday: .monday), try day("2026-12-14"))
        XCTAssertEqual(wednesday.weekStart(firstWeekday: .sunday), try day("2026-12-13"))
        XCTAssertEqual(try day("2026-12-14").weekStart(firstWeekday: .monday), try day("2026-12-14"))
        XCTAssertEqual(try day("2026-12-20").weekStart(firstWeekday: .monday), try day("2026-12-14"))
        XCTAssertEqual(try day("2026-12-20").weekStart(firstWeekday: .sunday), try day("2026-12-20"))
        XCTAssertEqual(DayKey.weekStart(ofDayNumber: 20_803, firstWeekday: .monday), 20_801)
        XCTAssertEqual(DayKey.weekStart(ofDayNumber: 20_801, firstWeekday: .monday), 20_801)
    }

    func testAWeekCrossesTheYearEnd() throws {
        XCTAssertEqual(try day("2027-01-01").weekStart(firstWeekday: .monday), try day("2026-12-28"))
        XCTAssertEqual(try day("2027-01-01").weekStart(firstWeekday: .saturday), try day("2026-12-26"))
    }

    func testAWeekStartBeforeTheYearOneIsNil() throws {
        // 0001-01-01 was a Monday.
        XCTAssertEqual(try day("0001-01-01").weekStart(firstWeekday: .monday), try day("0001-01-01"))
        XCTAssertNil(try day("0001-01-01").weekStart(firstWeekday: .sunday))
        XCTAssertEqual(try day("9999-12-31").weekStart(firstWeekday: .monday), try day("9999-12-27"))
    }
}
