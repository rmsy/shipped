// StoreTestSupport.swift
import Foundation
import XCTest
@testable import SharedKit

/// A store in a fresh temporary folder, removed after the test.
class StoreTestCase: XCTestCase {
    var directory: URL!
    let t0 = Date(timeIntervalSince1970: 1_797_350_531)

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try super.tearDownWithError()
    }

    /// A store of its own over `directory`, standing in for another process.
    func makeStore() throws -> SharedStore {
        try SharedStore(directory: directory, clock: { [t0] in t0 })
    }

    func day(_ raw: String = "2026-12-15") throws -> DayKey {
        try XCTUnwrap(DayKey(rawValue: raw))
    }

    func commit(_ number: Int, weight: Int = 1) throws -> CommitRecord {
        let hex = String(number, radix: 16)
        let id = try XCTUnwrap(CommitID(rawValue: String(repeating: "0", count: 12 - hex.count) + hex))
        return CommitRecord(id: id, repo: "rmsy/shipped", branch: "main", defaultBranch: "main",
                            accounts: [406_387], receivedAt: t0, landedAt: t0, weight: weight,
                            messageLine: "Commit \(number)")
    }

    /// Expects `store` to announce a change that `matches`.
    func expectChange(from store: SharedStore, where matches: @escaping @Sendable (SharedStore.Change) -> Bool = { _ in true })
        -> XCTestExpectation {
        expectation(forNotification: SharedStore.didChange, object: nil) { notification in
            guard (notification.object as AnyObject?) === store, let change = SharedStore.Change(notification) else {
                return false
            }
            return matches(change)
        }
    }

    func fileURL<Value>(_ key: StoreKey<Value>) -> URL {
        directory.appendingPathComponent(key.path)
    }

    /// Kills a process at one of its steps on disk: that step and every
    /// later one fail.
    final class Kill: Sendable {
        struct Killed: Error {}

        private let left: Locked<Int>
        var happened: Bool { left.withLock { $0 <= 0 } }

        /// Before the `step`th step from now, counting from 1.
        init(beforeStep step: Int) {
            left = Locked(step)
        }

        func step() throws {
            try left.withLock { left in
                left -= 1
                if left <= 0 { throw Killed() }
            }
        }
    }

    /// A store in a process that `kill` kills.
    func makeStore(_ kill: Kill) throws -> SharedStore {
        let dying = try makeStore()
        dying.files.beforeStep = { try kill.step() }
        return dying
    }

    /// Runs `save` in a process that is killed before its first step on
    /// disk, then again from the same start in one killed before its second,
    /// and so on until one finishes. `check` runs after each, with the store
    /// as the next process opens it. `directory` is that process's folder
    /// meanwhile.
    func killedAtEachStep(_ save: (SharedStore) async throws -> Void,
                          check: (_ next: SharedStore, _ step: Int) async throws -> Void) async throws {
        let start = try XCTUnwrap(directory)
        defer { directory = start }
        for step in 1...100 {
            directory = start.appendingPathExtension("step-\(step)")
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.copyItem(at: start, to: directory)

            let kill = Kill(beforeStep: step)
            // A save already committed when the kill comes doesn't throw.
            do { try await save(makeStore(kill)) } catch is Kill.Killed {}
            try await check(makeStore(), step)
            if !kill.happened {
                XCTAssertGreaterThan(step, 2, "a save of one step has nothing to cut in two")
                return
            }
        }
        XCTFail("the save never finished")
    }
}
