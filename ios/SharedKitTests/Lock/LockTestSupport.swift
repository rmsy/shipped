// LockTestSupport.swift
import XCTest
@testable import SharedKit

/// Builders and fakes shared by the lock tests. Times are in Chicago with
/// the day ending at 4:00 AM, so December 16, 2026 (a Wednesday) runs from
/// 10:00 UTC that day to 10:00 UTC on December 17.
enum Lock {
    static let picks = Data("picks".utf8)

    /// A device with Screen Time allowed and apps picked.
    static func device(screenTimeAllowed: Bool = true, picks: Data? = Lock.picks) -> DeviceSetup {
        DeviceSetup(deviceID: UUID(), screenTimeAllowed: screenTimeAllowed, appSelection: picks)
    }

    /// Settings with Isaac's account linked and every day counting unless
    /// `countingDays` says otherwise.
    static func settings(goal: Int = 2, countingDays: Set<Weekday> = Set(Weekday.allCases),
                         dayEnd: DayEnd = .fourAM,
                         accounts: [LinkedAccount]? = nil) throws -> UserSettings {
        var settings = try Counting.settings(goal: goal, accounts: accounts)
        settings.countingDays = Counting.stamped(try XCTUnwrap(CountingDays(countingDays)))
        settings.dayEnd = Counting.stamped(dayEnd)
        return settings
    }

    static func active(checkedAt: String = "2026-12-16T12:00:00Z") throws -> SubscriptionState {
        SubscriptionState(status: .active, expiresAt: try Counting.time("2027-01-10T00:00:00Z"),
                          checkedAt: try Counting.time(checkedAt))
    }

    /// A day's record holding `count` commits that landed at `time`.
    static func record(_ day: String, commits count: Int, at time: String) throws -> DayRecord {
        let landed = try Counting.time(time)
        let commits = try (0..<count).map { try Counting.direct($0 + 1, at: landed) }
        return DayLedger.adding(commits, to: DayRecord(day: try Counting.day(day)))
    }

    /// A pass used at `start`, in the pass week named by `week` (a Monday).
    static func pass(from start: String, minutes: Int = 60, week: String = "2026-12-14",
                     on device: UUID? = nil) throws -> PassUse {
        let started = try Counting.time(start)
        return PassUse(week: try Counting.day(week), startedAt: started,
                       endsAt: started.addingTimeInterval(Double(minutes) * 60), usedOn: device)
    }
}

/// A shield that records what it was told.
final class FakeShield: LockShield {
    var reading: PicksReading = .picked
    private(set) var applied: [(locked: Bool, picks: Data?)] = []

    var lastLocked: Bool? { applied.last?.locked }

    func read(_ picks: Data) -> PicksReading { reading }

    func apply(locked: Bool, picks: Data?) {
        applied.append((locked, picks))
    }
}

/// A scheduler that records each registration.
final class FakeScheduler: DayEndScheduler {
    struct Failure: Error {}

    var registered = false
    var fails = false
    private(set) var registrations: [DayEnd] = []

    func isRegistered() -> Bool { registered }

    func register(dayEnd: DayEnd) throws {
        if fails { throw Failure() }
        registered = true
        registrations.append(dayEnd)
    }
}
