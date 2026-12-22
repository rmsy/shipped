import XCTest
@testable import SharedKit

/// A save of several files that is cut off at each step in turn, as when iOS
/// kills the process: the next process finds all of it or none of it.
final class InterruptedSaveTests: LockStoreTestCase {
    func testASaveOfSeveralFilesLandsWholeOrNotAtAll() async throws {
        let days = try [day("2026-12-14"), day("2026-12-15")]
        try store.write { transaction in
            for day in days { try transaction.write(.day(day), DayRecord(day: day, commits: [self.commit(1)])) }
        }

        var outcomes: Set<Bool> = []
        try await killedAtEachStep({ store in
            try store.write { transaction in
                for day in days { try transaction.update(.day(day)) { $0.commits.append(try self.commit(2)) } }
                try transaction.update(.settings) { $0.goal = Stamped(7, changedAt: self.t0) }
                try transaction.update(.syncedMarkers) { $0.lastReviewPromptAt = self.t0 }
                try transaction.update(.deviceMarkers) { $0.logAsOf = self.t0 }
            }
        }, check: { next, step in
            let landed = try days.map { try next.read(.day($0)).commits.count == 2 } + [
                next.read(.settings).goal.value == 7,
                next.read(.syncedMarkers).lastReviewPromptAt == t0,
                next.read(.deviceMarkers).logAsOf == t0
            ]
            XCTAssertEqual(Set(landed).count, 1, "killed before step \(step): \(landed)")
            outcomes.formUnion(landed)
        })
        XCTAssertEqual(outcomes, [false, true], "some kills come before the save, and some after")
    }

    /// Saves a commit and the log's position in a process killed before
    /// `step`: 1 clears the staging folder, 2 and 3 write the files there, 4
    /// makes them the pending save, 5 and 6 move them into place, 7 ends it.
    private func saveCommitAndPosition(killedAtStep step: Int) throws {
        let today = try day()
        let kill = Kill(beforeStep: step)
        let dying = try makeStore(kill)
        do {
            try dying.write { transaction in
                try transaction.update(.day(today)) { $0.commits = [try self.commit(1)] }
                try transaction.update(.deviceMarkers) { $0.logAsOf = self.t0 }
            }
            XCTAssertGreaterThan(step, 4, "only a committed save may report success")
        } catch is Kill.Killed {
            XCTAssertLessThanOrEqual(step, 4, "a committed save may not report failure")
        }
        XCTAssertTrue(kill.happened)
    }

    func testAStoreAlreadyOpenReadsThePendingSaveWhole() throws {
        for step in [5, 6] {
            try saveCommitAndPosition(killedAtStep: step)
            XCTAssertTrue(store.files.hasPendingSave)
            XCTAssertEqual(try store.dayKeys(), [try day()])
            XCTAssertEqual(try store.read(.day(day())).commits.count, 1)
            XCTAssertEqual(try store.read(.deviceMarkers).logAsOf, t0)

            // Back to the start for the next step.
            try FileManager.default.removeItem(at: directory)
            store = try makeStore()
        }
    }

    func testTheNextWriteFinishesTheSaveAndSaysSo() throws {
        try saveCommitAndPosition(killedAtStep: 6)
        let hooked = Locked<[SharedStore.Change]>([])
        store.addAfterWriteHook { change in hooked.withLock { $0.append(change) } }
        let told = expectChange(from: store) { $0.origin == .otherProcess && $0.domains == [.synced, .device] }

        // One that itself writes nothing.
        try store.write { transaction in
            XCTAssertEqual(try transaction.read(.day(self.day())).commits.count, 1)
            XCTAssertEqual(try transaction.read(.deviceMarkers).logAsOf, self.t0)
        }
        XCTAssertFalse(store.files.hasPendingSave)
        XCTAssertEqual(try store.read(.day(day())).commits.count, 1)
        XCTAssertEqual(try store.read(.deviceMarkers).logAsOf, t0)
        XCTAssertEqual(hooked.withLock { $0.map(\.domains) }, [[.synced, .device]], "so the widgets reload")
        wait(for: [told], timeout: 1)
    }

    func testAFinishedSaveIsAnnouncedEvenIfTheWriteThatFinishedItFails() throws {
        try saveCommitAndPosition(killedAtStep: 6)
        // Finishing takes two steps, a move and removing the folder; the
        // write's own save is the third.
        let failing = try makeStore(Kill(beforeStep: 3))
        let hooked = Locked<[SharedStore.Change]>([])
        failing.addAfterWriteHook { change in hooked.withLock { $0.append(change) } }

        XCTAssertThrowsError(try failing.update(.settings) { $0.goal = Stamped(7, changedAt: self.t0) })
        XCTAssertFalse(failing.files.hasPendingSave)
        XCTAssertEqual(hooked.withLock { $0.map(\.domains) }, [[.synced, .device]])
        XCTAssertEqual(try store.read(.day(day())).commits.count, 1)
        XCTAssertNotEqual(try store.read(.settings).goal.value, 7)
    }

    func testAnOlderPendingFileNeverReplacesALaterWrite() throws {
        try saveCommitAndPosition(killedAtStep: 5)
        let later = t0.addingTimeInterval(60)
        try store.update(.deviceMarkers) { $0.logAsOf = later }
        XCTAssertEqual(try makeStore().read(.deviceMarkers).logAsOf, later)
        XCTAssertEqual(try makeStore().read(.day(day())).commits.count, 1)
    }

    func testASaveCutOffBeforeItWasWholeIsDroppedByTheNext() throws {
        try saveCommitAndPosition(killedAtStep: 3)
        try store.write { transaction in
            try transaction.update(.settings) { $0.goal = Stamped(7, changedAt: self.t0) }
            try transaction.update(.syncedMarkers) { $0.lastReviewPromptAt = self.t0 }
        }
        XCTAssertEqual(try store.read(.settings).goal.value, 7)
        XCTAssertEqual(try store.dayKeys(), [])
        XCTAssertNil(try store.read(.deviceMarkers).logAsOf)
    }

    /// The lock's save, where `device/day-filing.json` says the recent days
    /// are filed by the new day end.
    func testMovingTheDayEndFilesEveryDayAfterAKill() async throws {
        try setUpDevice()
        try run(at: "2026-12-15T15:30:00Z")
        // 9:00 AM on the 15th, and 2:30 AM on the 16th.
        try store.update(.day(Counting.day("2026-12-15"))) { record in
            record = DayLedger.adding([try Counting.direct(1, at: Counting.time("2026-12-15T15:00:00Z")),
                                       try Counting.direct(2, at: Counting.time("2026-12-16T08:30:00Z"))], to: record)
        }
        try run(at: "2026-12-16T10:00:00Z", .dayEnd)
        let twoAM = try Counting.dayEnd(120)
        try store.update(.settings) { settings in
            settings.dayEnd = Stamped(twoAM, changedAt: settings.dayEnd.changedAt.addingTimeInterval(60))
        }

        try await killedAtEachStep({ dying in
            store = dying
            try run(at: "2026-12-16T18:00:00Z", .settingsChanged)
        }, check: { next, step in
            store = next
            try run(at: "2026-12-16T18:01:00Z")
            XCTAssertEqual(try record("2026-12-15").close?.counted, 1, "killed before step \(step)")
            XCTAssertEqual(try record("2026-12-16").commits.map(\.id), [try Counting.id(2)],
                           "killed before step \(step)")
        })
    }

    /// The lock's save again, where yesterday's close says the commit that
    /// left it is in today's record.
    func testAnOlderCloseIsWorkedOutWithTheDayItsCommitMovesToAfterAKill() async throws {
        try setUpDevice(settings: try Lock.settings(dayEnd: try Counting.dayEnd(120)))
        try run(at: "2026-12-16T18:00:00Z")
        // A device still on a 4:00 AM day end closed December 15 with the
        // commit from 2:30 AM on the 16th, and iCloud brought that day here.
        try store.update(.day(Counting.day("2026-12-15"))) { record in
            record = DayLedger.adding([try Counting.direct(1, at: Counting.time("2026-12-16T08:30:00Z"))], to: record)
            record.close = DayClose(goal: 2, counted: 1, kind: .counting,
                                    closedAt: try Counting.time("2026-12-16T10:00:00Z"),
                                    countedBy: DayEndBasis(dayEnd: .fourAM, timeZone: "America/Chicago",
                                                           changedAt: try Counting.time("2025-11-01T00:00:00Z")))
        }

        try await killedAtEachStep({ dying in
            store = dying
            try run(at: "2026-12-16T18:05:00Z", .push)
        }, check: { next, step in
            store = next
            try run(at: "2026-12-16T18:06:00Z")
            XCTAssertEqual(try record("2026-12-15").close?.counted, 0, "killed before step \(step)")
            XCTAssertEqual(try record("2026-12-16").commits.map(\.id), [try Counting.id(1)],
                           "killed before step \(step)")
        })
    }
}
