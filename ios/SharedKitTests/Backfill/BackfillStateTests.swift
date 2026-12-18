// BackfillStateTests.swift
import XCTest
@testable import SharedKit

/// What gap filling and the repo list remember on this device.
final class BackfillStateTests: XCTestCase {
    func testTheStateIsKeptInTheAppsDefaults() throws {
        let suite = "BackfillStateTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(Backfill.load(defaults), BackfillState())

        var state = BackfillState()
        state.heardFrom = try Counting.time("2026-12-01T00:00:00Z")
        state.gaps = [BackfillState.Gap(start: try Counting.time("2026-11-30T23:00:00Z"),
                                        end: try Counting.time("2026-12-09T13:00:00Z"), done: ["406387/rmsy/shipped"])]
        state.rateLimitedUntil = try Counting.time("2026-12-16T23:00:00Z")
        Backfill.save(state, to: defaults)

        XCTAssertEqual(Backfill.load(defaults), state)
    }

    func testARepoIsNamedTheSameWhateverItsCase() {
        XCTAssertEqual(BackfillState.Gap.key(406_387, "RMSY/Shipped"), "406387/rmsy/shipped")
    }
}
