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
}
