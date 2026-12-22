// RouterResetTests.swift
import XCTest
@testable import Shipped

@MainActor
final class RouterResetTests: XCTestCase {
    func testClosesEverythingPresentedAndShowsTheTabAtItsRoot() {
        let router = Router(tab: .today)
        router.show(.help)
        router.tab = .you
        router.show(.settings)
        router.show(.recap)
        router.show(.share(.streak))
        router.show(.help)

        router.reset(to: .today)

        XCTAssertEqual(router.tab, .today)
        XCTAssertEqual(router.paths[.today], [])
        XCTAssertTrue(router.layers.isEmpty)
        XCTAssertEqual(router.paths[.you], [.settings], "Other tabs keep their place")
    }

    func testWorksWithNothingPresented() {
        let router = Router(tab: .history)
        router.reset(to: .history)
        XCTAssertEqual(router.tab, .history)
        XCTAssertEqual(router.paths[.history], [])
        XCTAssertTrue(router.layers.isEmpty)
    }
}
