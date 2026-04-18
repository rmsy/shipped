// DedupRingTests.swift
import XCTest
@testable import SharedKit

final class DedupRingTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "DedupRingTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testRememberAndContains() {
        let ring = DedupRing(defaults: defaults, key: "k", capacity: 5)
        XCTAssertFalse(ring.contains("a"))
        XCTAssertTrue(ring.remember("a"))
        XCTAssertTrue(ring.contains("a"))
        XCTAssertFalse(ring.remember("a")) // duplicate
    }

    func testCapacityEvictsOldest() {
        let ring = DedupRing(defaults: defaults, key: "k", capacity: 3)
        ring.remember("a")
        ring.remember("b")
        ring.remember("c")
        ring.remember("d")
        XCTAssertFalse(ring.contains("a"))
        XCTAssertTrue(ring.contains("b"))
        XCTAssertTrue(ring.contains("c"))
        XCTAssertTrue(ring.contains("d"))
    }

    func testPersistenceAcrossInit() {
        let ring1 = DedupRing(defaults: defaults, key: "k", capacity: 5)
        ring1.remember("x")
        let ring2 = DedupRing(defaults: defaults, key: "k", capacity: 5)
        XCTAssertTrue(ring2.contains("x"))
    }
}
