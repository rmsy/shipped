// PassRulesTests.swift
import XCTest
@testable import SharedKit

/// Times are UTC; the zone is Chicago (UTC-6 in December) unless a test
/// says otherwise. December 14, 2026 is a Monday, so with the day ending at
/// 4:00 AM the pass week starts at 10:00 UTC that day.
final class PassRulesTests: XCTestCase {
    private let device = UUID()

    private func use(_ start: String, week: String, minutes: Int = 60, on device: UUID? = nil) throws -> PassUse {
        let started = try Counting.time(start)
        return PassUse(week: try Counting.day(week), startedAt: started,
                       endsAt: started.addingTimeInterval(TimeInterval(minutes * 60)), usedOn: device)
    }

    /// `value` as a newer version of the app would write it, with a field
    /// this version doesn't know.
    private func withNewerField(_ value: PassUse, mood: String = "great") throws -> PassUse {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(
            with: ContractCoding.modelEncoder().encode(value)) as? [String: Any])
        json["mood"] = mood
        return try ContractCoding.decoder().decode(PassUse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func week(_ time: String, dayEnd: DayEnd = .fourAM, zone: TimeZone? = nil) throws -> DayKey {
        try PassRules.week(containing: Counting.time(time), dayEnd: dayEnd, timeZone: zone ?? Counting.chicago())
    }

    private func availability(_ uses: [PassUse], at time: String, dayEnd: DayEnd = .fourAM,
                              zone: TimeZone? = nil) throws -> PassAvailability {
        try PassRules.availability(uses: uses, now: Counting.time(time), dayEnd: dayEnd,
                                   timeZone: zone ?? Counting.chicago())
    }

    // MARK: The week

    func testTheWeekStartsMondayAtTheDayEnd() throws {
        XCTAssertEqual(try week("2026-12-14T09:59:59Z"), try Counting.day("2026-12-07"))
        XCTAssertEqual(try week("2026-12-14T10:00:00Z"), try Counting.day("2026-12-14"))
        XCTAssertEqual(try week("2026-12-20T23:00:00Z"), try Counting.day("2026-12-14"))
        XCTAssertEqual(try week("2026-12-21T09:59:59Z"), try Counting.day("2026-12-14"))
        XCTAssertEqual(try PassRules.start(ofWeek: Counting.day("2026-12-14"), dayEnd: .fourAM,
                                           timeZone: Counting.chicago()),
                       try Counting.time("2026-12-14T10:00:00Z"))
    }

    func testAChangedDayEndMovesTheReset() throws {
        let midnight = try XCTUnwrap(DayEnd(minutesAfterMidnight: 0))
        XCTAssertEqual(try week("2026-12-14T05:59:59Z", dayEnd: midnight), try Counting.day("2026-12-07"))
        XCTAssertEqual(try week("2026-12-14T06:00:00Z", dayEnd: midnight), try Counting.day("2026-12-14"))

        let twoThirty = try XCTUnwrap(DayEnd(minutesAfterMidnight: 150))
        XCTAssertEqual(try week("2026-12-14T08:29:59Z", dayEnd: twoThirty), try Counting.day("2026-12-07"))
        XCTAssertEqual(try week("2026-12-14T08:30:00Z", dayEnd: twoThirty), try Counting.day("2026-12-14"))

        // A pass used last Monday at 3:00 AM, after the day end moved to
        // 2:30: this week's, so it's used until next Monday at 2:30.
        let used = try use("2026-12-14T09:00:00Z", week: "2026-12-14")
        XCTAssertEqual(try availability([used], at: "2026-12-16T18:00:00Z", dayEnd: twoThirty),
                       .used(used, nextAt: try Counting.time("2026-12-21T08:30:00Z")))
    }

    func testTheResetFollowsTheZoneTheWeekIsReadIn() throws {
        let tokyo = try Counting.zone("Asia/Tokyo")
        // Used Wednesday in Chicago.
        let used = try use("2026-12-16T18:00:00Z", week: "2026-12-14")
        // In Tokyo, Monday's 4:00 AM is 19:00 UTC on Sunday: a new week.
        XCTAssertEqual(try week("2026-12-20T18:59:59Z", zone: tokyo), try Counting.day("2026-12-14"))
        XCTAssertEqual(try week("2026-12-20T19:00:00Z", zone: tokyo), try Counting.day("2026-12-21"))
        XCTAssertEqual(try availability([used], at: "2026-12-20T18:00:00Z", zone: tokyo),
                       .used(used, nextAt: try Counting.time("2026-12-20T19:00:00Z")))
        XCTAssertEqual(try availability([used], at: "2026-12-20T19:00:00Z", zone: tokyo), .available)
        // Still Sunday in Chicago.
        XCTAssertEqual(try availability([used], at: "2026-12-20T19:00:00Z"),
                       .used(used, nextAt: try Counting.time("2026-12-21T10:00:00Z")))
    }

    func testTheResetHoldsAcrossADaylightSavingChange() throws {
        // Clocks went forward on Sunday, March 8, 2026: Monday's 4:00 AM is
        // 9:00 UTC, an hour earlier than in winter.
        XCTAssertEqual(try PassRules.start(ofWeek: Counting.day("2026-03-09"), dayEnd: .fourAM,
                                           timeZone: Counting.chicago()),
                       try Counting.time("2026-03-09T09:00:00Z"))
        XCTAssertEqual(try week("2026-03-09T08:59:59Z"), try Counting.day("2026-03-02"))
        XCTAssertEqual(try week("2026-03-09T09:00:00Z"), try Counting.day("2026-03-09"))
    }

    // MARK: Using it

    func testAPassLastsOneHourFromWhenItIsUsed() throws {
        let now = try Counting.time("2026-12-16T18:00:00Z")
        let used = try XCTUnwrap(PassRules.use(at: now, uses: [], dayEnd: .fourAM, timeZone: Counting.chicago(),
                                               deviceID: device))
        XCTAssertEqual(used, PassUse(week: try Counting.day("2026-12-14"), startedAt: now,
                                     endsAt: try Counting.time("2026-12-16T19:00:00Z"), usedOn: device))

        XCTAssertEqual(try availability([used], at: "2026-12-16T18:00:00Z"), .running(used))
        XCTAssertEqual(try availability([used], at: "2026-12-16T18:59:59Z"), .running(used))
        XCTAssertEqual(try availability([used], at: "2026-12-16T19:00:00Z"),
                       .used(used, nextAt: try Counting.time("2026-12-21T10:00:00Z")))
        XCTAssertEqual(try availability([used], at: "2026-12-21T10:00:00Z"), .available)
    }

    func testOnePassAWeek() throws {
        let used = try use("2026-12-14T15:00:00Z", week: "2026-12-14")
        for time in ["2026-12-14T15:30:00Z", "2026-12-18T12:00:00Z"] {
            XCTAssertNil(try PassRules.use(at: Counting.time(time), uses: [used], dayEnd: .fourAM,
                                           timeZone: Counting.chicago(), deviceID: device), time)
        }
        XCTAssertNotNil(try PassRules.use(at: Counting.time("2026-12-21T10:00:00Z"), uses: [used], dayEnd: .fourAM,
                                          timeZone: Counting.chicago(), deviceID: device))
    }

    func testAPassUsedBeforeMondaysResetBelongsToTheWeekThatIsEnding() throws {
        // Monday, 3:30 AM in Chicago.
        let now = try Counting.time("2026-12-14T09:30:00Z")
        let used = try XCTUnwrap(PassRules.use(at: now, uses: [], dayEnd: .fourAM, timeZone: Counting.chicago(),
                                               deviceID: device))
        XCTAssertEqual(used.week, try Counting.day("2026-12-07"))
        // It runs past the reset, and while it runs there's no second pass.
        XCTAssertEqual(try availability([used], at: "2026-12-14T10:15:00Z"), .running(used))
        XCTAssertNil(try PassRules.use(at: Counting.time("2026-12-14T10:15:00Z"), uses: [used], dayEnd: .fourAM,
                                       timeZone: Counting.chicago(), deviceID: device))
        // Once it ends, the new week's pass is there.
        XCTAssertEqual(try availability([used], at: "2026-12-14T10:30:00Z"), .available)
    }

    // MARK: Two devices

    func testTwoUsesInOneWeekAreOnePassTheEarlierWhole() throws {
        let phone = try use("2026-12-16T15:00:00Z", week: "2026-12-14", on: UUID())
        let pad = try use("2026-12-16T15:30:00Z", week: "2026-12-14", on: UUID())
        XCTAssertEqual(PassRules.merged([phone, pad]), [phone])
        XCTAssertEqual(PassRules.merged([pad, phone]), [phone])
        // One hour, not two: the iPad's use doesn't run on past the phone's.
        XCTAssertEqual(try availability([pad, phone], at: "2026-12-16T15:45:00Z"), .running(phone))
        XCTAssertEqual(try availability([pad, phone], at: "2026-12-16T16:10:00Z"),
                       .used(phone, nextAt: try Counting.time("2026-12-21T10:00:00Z")))
    }

    func testTwoUsesAtTheSameMomentPickTheSameOneEitherWay() throws {
        let a = try use("2026-12-16T15:00:00Z", week: "2026-12-14", on: UUID())
        let b = try use("2026-12-16T15:00:00Z", week: "2026-12-14", on: UUID())
        XCTAssertEqual(PassRules.merged([a, b]), PassRules.merged([b, a]))
        XCTAssertEqual(PassRules.merged([a, b]).count, 1)
    }

    func testUsesDifferingOnlyInNewerFieldsPickTheSameOneInAnyOrder() throws {
        // Same start, end and device: only fields a newer version wrote
        // differ. Sync keeps the whole use, so the pick can't depend on order.
        let plain = try use("2026-12-16T15:00:00Z", week: "2026-12-14", on: device)
        let great = try withNewerField(plain)
        let fine = try withNewerField(plain, mood: "fine")
        XCTAssertNotEqual(great, plain)
        XCTAssertNotEqual(great, fine)
        let orders = [[plain, great, fine], [plain, fine, great], [great, plain, fine],
                      [great, fine, plain], [fine, plain, great], [fine, great, plain]]
        let picks = orders.map(PassRules.merged)
        XCTAssertEqual(picks[0].count, 1)
        for pick in picks { XCTAssertEqual(pick, picks[0]) }
        XCTAssertEqual(PassRules.merged([plain, great]), PassRules.merged([great, plain]))
        // Merging the pick again changes nothing.
        XCTAssertEqual(PassRules.merged(picks[0] + [plain]), picks[0])
    }

    func testAnEarlierStartWinsOverNewerFields() throws {
        let phone = try use("2026-12-16T15:00:00Z", week: "2026-12-14", on: UUID())
        let pad = try withNewerField(try use("2026-12-16T15:30:00Z", week: "2026-12-14", on: UUID()))
        XCTAssertEqual(PassRules.merged([pad, phone]), [phone])
        XCTAssertEqual(PassRules.merged([phone, pad]), [phone])
    }

    func testUsesInDifferentWeeksAreKept() throws {
        let last = try use("2026-12-09T15:00:00Z", week: "2026-12-07")
        let this = try use("2026-12-16T15:00:00Z", week: "2026-12-14")
        XCTAssertEqual(PassRules.merged([this, last]), [last, this])
        XCTAssertEqual(try availability([last], at: "2026-12-16T12:00:00Z"), .available)
    }

    func testOfTwoWeeksPassesRunningAtOnceTheOneEndingLastIsRunning() throws {
        // Two devices offline either side of Monday's reset.
        let before = try use("2026-12-14T09:30:00Z", week: "2026-12-07")
        let after = try use("2026-12-14T10:10:00Z", week: "2026-12-14")
        XCTAssertEqual(try availability([before, after], at: "2026-12-14T10:20:00Z"), .running(after))
        XCTAssertEqual(PassRules.running(uses: [after, before], at: try Counting.time("2026-12-14T10:20:00Z")),
                       after)
    }

    // MARK: Running

    func testRunningIsTheEarlierUsesHourOnly() throws {
        let phone = try use("2026-12-16T15:00:00Z", week: "2026-12-14", on: UUID())
        let pad = try use("2026-12-16T15:30:00Z", week: "2026-12-14", on: UUID())
        func running(at time: String) throws -> PassUse? {
            PassRules.running(uses: [pad, phone], at: try Counting.time(time))
        }
        XCTAssertNil(try running(at: "2026-12-16T14:59:59Z"))
        XCTAssertEqual(try running(at: "2026-12-16T15:00:00Z"), phone)
        XCTAssertEqual(try running(at: "2026-12-16T15:45:00Z"), phone)
        // The iPad's later use doesn't run on past the phone's hour.
        XCTAssertNil(try running(at: "2026-12-16T16:00:00Z"))
        XCTAssertNil(try running(at: "2026-12-16T16:15:00Z"))
        XCTAssertNil(PassRules.running(uses: [], at: try Counting.time("2026-12-16T15:00:00Z")))
    }

    func testAUseFromAClockAheadCountsAsUsedNotRunning() throws {
        let ahead = try use("2026-12-16T19:00:00Z", week: "2026-12-14")
        XCTAssertEqual(try availability([ahead], at: "2026-12-16T18:00:00Z"),
                       .used(ahead, nextAt: try Counting.time("2026-12-21T10:00:00Z")))
    }
}
