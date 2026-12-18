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

    private func assertDate(_ iso: String, is expected: String, in zone: TimeZone,
                            file: StaticString = #filePath, line: UInt = #line) throws {
        let date = DayKey(containing: try Counting.time(iso), in: zone)
        XCTAssertEqual(date?.rawValue, expected, iso, file: file, line: line)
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

    // MARK: Noon

    func testNoonIsTwelveOnTheDaysDate() throws {
        let day = try Counting.day("2026-12-16")
        XCTAssertEqual(day.noon(in: try Counting.chicago()), try Counting.time("2026-12-16T18:00:00Z"))
        XCTAssertEqual(day.noon(in: try Counting.zone("Asia/Tokyo")), try Counting.time("2026-12-16T03:00:00Z"))
        XCTAssertEqual(day.noon(in: try Counting.zone("Asia/Kolkata")), try Counting.time("2026-12-16T06:30:00Z"))
    }

    func testNoonOnADayWhoseMidnightIsSkipped() throws {
        // São Paulo's clocks jumped from midnight to 1:00 AM on November 4,
        // 2018, so the day started at 1:00 AM; noon was still noon, -02:00.
        let saoPaulo = try Counting.zone("America/Sao_Paulo")
        XCTAssertEqual(try Counting.day("2018-11-04").noon(in: saoPaulo), try Counting.time("2018-11-04T14:00:00Z"))
        XCTAssertEqual(try Counting.day("2018-11-03").noon(in: saoPaulo), try Counting.time("2018-11-03T15:00:00Z"))
    }

    func testNoonOnDaylightSavingDays() throws {
        let chicago = try Counting.chicago()
        // Spring forward and fall back happen before noon: CDT, then CST.
        XCTAssertEqual(try Counting.day("2027-03-14").noon(in: chicago), try Counting.time("2027-03-14T17:00:00Z"))
        XCTAssertEqual(try Counting.day("2027-11-07").noon(in: chicago), try Counting.time("2027-11-07T18:00:00Z"))
    }

    func testNoonOnADateTheZoneSkipsIsTheJump() throws {
        // Samoa went from the end of December 29, 2011 (-10:00) straight to
        // December 31 (+14:00).
        let apia = try Counting.zone("Pacific/Apia")
        XCTAssertEqual(try Counting.day("2011-12-30").noon(in: apia), try Counting.time("2011-12-30T10:00:00Z"))
        XCTAssertEqual(try Counting.day("2011-12-29").noon(in: apia), try Counting.time("2011-12-29T22:00:00Z"))
        XCTAssertEqual(try Counting.day("2011-12-31").noon(in: apia), try Counting.time("2011-12-30T22:00:00Z"))
    }

    // MARK: The date a time falls on

    func testTheDateIsTheClocksNotTheDayEnds() throws {
        let chicago = try Counting.chicago()
        // 11:59:59 PM on December 15 and midnight on December 16, CST.
        try assertDate("2026-12-16T05:59:59Z", is: "2026-12-15", in: chicago)
        try assertDate("2026-12-16T06:00:00Z", is: "2026-12-16", in: chicago)
        // 3:59 AM: already the 16th, though Shipped's day is still the 15th.
        try assertDate("2026-12-16T09:59:00Z", is: "2026-12-16", in: chicago)
        try assertDay("2026-12-16T09:59:00Z", is: "2026-12-15", in: chicago)
    }

    func testTheSameMomentIsAnotherDateInAnotherZone() throws {
        // 2 PM in Chicago on December 16.
        let moment = "2026-12-16T20:00:00Z"
        try assertDate(moment, is: "2026-12-16", in: try Counting.chicago())
        try assertDate(moment, is: "2026-12-17", in: try Counting.zone("Asia/Tokyo"))
        try assertDate(moment, is: "2026-12-17", in: try Counting.zone("Pacific/Kiritimati"))
        try assertDate(moment, is: "2026-12-16", in: try Counting.zone("Pacific/Pago_Pago"))
        // Kolkata is half an hour off the hour: 11:59:59 PM, then midnight.
        let kolkata = try Counting.zone("Asia/Kolkata")
        try assertDate("2026-12-16T18:29:59Z", is: "2026-12-16", in: kolkata)
        try assertDate("2026-12-16T18:30:00Z", is: "2026-12-17", in: kolkata)
    }

    func testADateWhoseMidnightIsSkippedStartsAtTheJump() throws {
        // São Paulo jumped from midnight to 1:00 AM on November 4, 2018.
        let saoPaulo = try Counting.zone("America/Sao_Paulo")
        try assertDate("2018-11-04T02:59:59Z", is: "2018-11-03", in: saoPaulo)
        try assertDate("2018-11-04T03:00:00Z", is: "2018-11-04", in: saoPaulo)
    }

    func testADateTheZoneSkipsIsNeverTheAnswer() throws {
        // Samoa went from the end of December 29, 2011 straight to
        // December 31.
        let apia = try Counting.zone("Pacific/Apia")
        try assertDate("2011-12-30T09:59:59Z", is: "2011-12-29", in: apia)
        try assertDate("2011-12-30T10:00:00Z", is: "2011-12-31", in: apia)
    }

    func testTheDateOutsideTheCalendarIsNil() throws {
        let utc = try Counting.zone("UTC")
        let firstMidnight = -719_162.0 * 86_400
        XCTAssertEqual(DayKey(containing: Date(timeIntervalSince1970: firstMidnight), in: utc),
                       try Counting.day("0001-01-01"))
        XCTAssertNil(DayKey(containing: Date(timeIntervalSince1970: firstMidnight - 1), in: utc))
        for seconds in [1e12, 1e300, -1e300, .infinity, .nan] {
            XCTAssertNil(DayKey(containing: Date(timeIntervalSince1970: seconds), in: utc))
        }
    }

    /// Across a year, in zones with odd offsets and changes at midnight,
    /// noon formats as 12:00 on the day's own date, and is on that date
    /// again when turned back into one.
    func testNoonShowsTheDaysDateInEveryZone() throws {
        let zones = ["America/Chicago", "Europe/London", "Australia/Lord_Howe", "America/Santiago",
                     "America/Sao_Paulo", "Asia/Kolkata", "Pacific/Chatham", "Pacific/Kiritimati", "UTC"]
        let first = try Counting.day("2018-01-01")
        let last = try Counting.day("2019-12-31")
        for identifier in zones {
            let zone = try Counting.zone(identifier)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            var day = first
            while day <= last {
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: day.noon(in: zone))
                XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour, parts.minute],
                               [day.year, day.month, day.day, 12, 0], "\(identifier) \(day)")
                XCTAssertEqual(DayKey(containing: day.noon(in: zone), in: zone), day, "\(identifier) \(day)")
                day = try XCTUnwrap(day.adding(days: 1))
            }
        }
    }

    // MARK: Clock times

    /// Minutes after `day`'s midnight that the clock shows at `time`, read
    /// back the way `Stats` reads a finish.
    private func minutes(at time: Date, on day: DayKey, in zone: TimeZone) throws -> Int {
        try XCTUnwrap(Stats.minutesIntoDay(of: time, on: day, timeZone: zone))
    }

    func testAClockTimeIsOnTheDaysDate() throws {
        let chicago = try Counting.chicago()
        let day = try Counting.day("2026-12-16")
        XCTAssertEqual(day.time(minutesAfterMidnight: 0, in: chicago), try Counting.time("2026-12-16T06:00:00Z"))
        XCTAssertEqual(day.time(minutesAfterMidnight: 18 * 60 + 10, in: chicago),
                       try Counting.time("2026-12-17T00:10:00Z"))
        XCTAssertEqual(day.time(minutesAfterMidnight: 12 * 60, in: chicago), day.noon(in: chicago))
    }

    func testAClockTimePastMidnightIsTheNextMorning() throws {
        let chicago = try Counting.chicago()
        let day = try Counting.day("2026-12-31")
        let time = day.time(minutesAfterMidnight: 24 * 60 + 90, in: chicago)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = chicago
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour, parts.minute], [2027, 1, 1, 1, 30])
        XCTAssertEqual(try minutes(at: time, on: day, in: chicago), 24 * 60 + 90)
    }

    func testAClockTimeTheClockSkipsHappensAtTheJump() throws {
        let chicago = try Counting.chicago()
        // 2:30 AM doesn't exist on March 14, 2027: 2:00 CST becomes 3:00
        // CDT at 08:00 UTC.
        let jump = try Counting.time("2027-03-14T08:00:00Z")
        let day = try Counting.day("2027-03-14")
        XCTAssertEqual(day.time(minutesAfterMidnight: 2 * 60 + 30, in: chicago), jump)
        // The same time, counted from the day before.
        let before = try Counting.day("2027-03-13")
        XCTAssertEqual(before.time(minutesAfterMidnight: 24 * 60 + 2 * 60 + 30, in: chicago), jump)
        // Read back, the clock shows 1:59:59, then 3:00.
        let justBefore = try XCTUnwrap(DayBoundary.clock(at: jump.addingTimeInterval(-1), in: chicago))
        XCTAssertEqual(justBefore.dayNumber, day.dayNumber)
        XCTAssertEqual(justBefore.seconds, 2 * 3600 - 1)
        XCTAssertEqual(DayBoundary.clock(at: jump, in: chicago)?.seconds, 3 * 3600)
        XCTAssertEqual(day.time(minutesAfterMidnight: 3 * 60, in: chicago), jump)
    }

    func testAClockTimeTheClockShowsTwiceIsTheFirst() throws {
        let chicago = try Counting.chicago()
        // 1:30 AM on November 7, 2027 happens at 06:30 UTC (CDT) and again
        // at 07:30 UTC (CST).
        let day = try Counting.day("2027-11-07")
        let first = try Counting.time("2027-11-07T06:30:00Z")
        let second = try Counting.time("2027-11-07T07:30:00Z")
        XCTAssertEqual(day.time(minutesAfterMidnight: 90, in: chicago), first)
        // Both read as 1:30 on that date.
        for time in [first, second] {
            let clock = try XCTUnwrap(DayBoundary.clock(at: time, in: chicago))
            XCTAssertEqual(clock.dayNumber, day.dayNumber)
            XCTAssertEqual(clock.seconds, 90 * 60)
        }
    }

    /// Across a year, in zones with odd offsets and changes at midnight,
    /// a clock time reads back as itself and shows that time on Foundation's
    /// calendar; a time the clock skips is the jump.
    func testClockTimesRoundTripInEveryZone() throws {
        let zones = ["America/Chicago", "Europe/London", "Australia/Lord_Howe", "America/Santiago",
                     "America/Sao_Paulo", "Asia/Kolkata", "Pacific/Chatham", "UTC"]
        let first = try Counting.day("2018-01-01")
        let last = try Counting.day("2018-12-31")
        for identifier in zones {
            let zone = try Counting.zone(identifier)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            var day = first
            while day <= last {
                for asked in stride(from: 0, to: 48 * 60, by: 47) {
                    let time = day.time(minutesAfterMidnight: asked, in: zone)
                    let read = try minutes(at: time, on: day, in: zone)
                    if read == asked {
                        let shown = try XCTUnwrap(day.adding(days: asked / (24 * 60)))
                        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
                        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour, parts.minute],
                                       [shown.year, shown.month, shown.day, asked % (24 * 60) / 60, asked % 60],
                                       "\(identifier) \(day) \(asked)")
                    } else {
                        // Skipped: the first moment that reads later.
                        XCTAssertGreaterThan(read, asked, "\(identifier) \(day) \(asked)")
                        XCTAssertLessThan(try minutes(at: time.addingTimeInterval(-1), on: day, in: zone), asked,
                                          "\(identifier) \(day) \(asked)")
                    }
                }
                day = try XCTUnwrap(day.adding(days: 1))
            }
        }
    }

    // MARK: The calendar's ends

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
        XCTAssertEqual(first.day.noon(in: utc), noon)
        // Noon on the last day there is, in a zone 14 hours ahead.
        let last = try Counting.day("9999-12-31")
        XCTAssertEqual(last.noon(in: try Counting.zone("Pacific/Kiritimati")),
                       Date(timeIntervalSince1970: 2_932_896 * 86_400 + 43_200 - 14 * 3600))
    }
}
