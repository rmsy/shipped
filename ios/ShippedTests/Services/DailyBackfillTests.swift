// DailyBackfillTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// When the app runs the daily GitHub backfill, with the run faked: after the
/// account refresh when the app opens or comes back, and last in a background
/// refresh.
@MainActor
final class DailyBackfillTests: XCTestCase {
    private var steps: [String] = []

    /// A registration with no Worker client, so it registers nothing.
    private func registration(refresh: @escaping @MainActor () async -> Void = {}) -> PushRegistration {
        PushRegistration(refresh: { [unowned self] in
            steps.append("refresh")
            await refresh()
        }, backfill: { [unowned self] in steps.append("backfill") })
    }

    // MARK: Opening the app

    func testEachOpenRunsTheBackfillOnceAfterTheRefresh() async {
        let registration = registration()

        await registration.check(.appOpen)
        XCTAssertEqual(steps, ["refresh", "backfill"])

        await registration.check(.appOpen)
        XCTAssertEqual(steps, ["refresh", "backfill", "refresh", "backfill"])
    }

    func testASettingsChangeDoesNotRunTheBackfill() async {
        await registration().check(.changed)

        XCTAssertEqual(steps, ["refresh"])
    }

    func testAnOpenDuringARefreshRunsTheBackfillOnceThatRefreshEnds() async {
        let started = expectation(description: "The refresh started")
        let (gate, hold) = AsyncStream<Void>.makeStream()
        let registration = registration {
            started.fulfill()
            for await _ in gate {}
        }
        let change = Task { await registration.check(.changed) }
        await fulfillment(of: [started])

        let opened = Task { await registration.check(.appOpen) }
        // Time for the open to get as far as it can.
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(steps, ["refresh"])

        hold.finish()
        await opened.value
        await change.value
        XCTAssertEqual(steps, ["refresh", "backfill"])
    }

    // MARK: Background refresh

    func testABackgroundRefreshRunsTheBackfillLast() async {
        let (done, steps) = await backgroundRefresh(.nothingNew)

        XCTAssertTrue(done)
        XCTAssertEqual(steps, ["catch up", "lock", "backfill"])
    }

    func testWithNoAnswerFromTheWorkerTheLockIsDecidedAndTheBackfillWaits() async {
        let (done, steps) = await backgroundRefresh(.offline)

        XCTAssertTrue(done)
        XCTAssertEqual(steps, ["catch up", "lock"])
    }

    func testAFailedCatchUpStillDecidesTheLock() async {
        let (done, steps) = await backgroundRefresh(nil)

        XCTAssertFalse(done)
        XCTAssertEqual(steps, ["catch up", "lock"])
    }

    private nonisolated func backgroundRefresh(_ outcome: CatchUp.Outcome?) async -> (done: Bool, steps: [String]) {
        var steps: [String] = []
        let done = await BackgroundRefresh.run(
            catchUp: { steps.append("catch up"); return outcome },
            decideLock: { steps.append("lock"); return true },
            backfill: { steps.append("backfill") }
        )
        return (done, steps)
    }
}
