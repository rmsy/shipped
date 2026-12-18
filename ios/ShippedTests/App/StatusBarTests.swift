// StatusBarTests.swift
import SwiftUI
import UIKit
import XCTest
@testable import Shipped

final class StatusBarTests: XCTestCase {
    func testTheTypeReadsOnTheBackground() {
        XCTAssertEqual(UIStatusBarStyle(on: .light), .darkContent)
        XCTAssertEqual(UIStatusBarStyle(on: .dark), .lightContent)
    }

    func testWithNoRequestTheSystemDecides() {
        let requests = StatusBarRequests()
        XCTAssertNil(requests.background)
        XCTAssertTrue(requests.isEmpty)
    }

    func testTheLastScreenToArriveWins() {
        let screen = Marker(), cover = Marker()
        var requests = StatusBarRequests()
        requests.set(.light, for: screen.id)
        requests.set(.dark, for: cover.id)
        XCTAssertEqual(requests.background, .dark)

        // The screen below changing its own doesn't take over.
        requests.set(nil, for: screen.id)
        XCTAssertEqual(requests.background, .dark)

        requests.remove(cover.id)
        XCTAssertNil(requests.background)
        XCTAssertFalse(requests.isEmpty)
    }

    func testALaterScreenAskingForTheSystemsOwnWins() {
        let screen = Marker(), cover = Marker()
        var requests = StatusBarRequests()
        requests.set(.light, for: screen.id)
        requests.set(nil, for: cover.id)
        XCTAssertNil(requests.background)

        requests.remove(cover.id)
        XCTAssertEqual(requests.background, .light)
    }

    func testAChangeAppliesInPlace() {
        let screen = Marker()
        var requests = StatusBarRequests()
        requests.set(.light, for: screen.id)
        requests.set(.dark, for: screen.id)
        XCTAssertEqual(requests.background, .dark)

        requests.remove(screen.id)
        XCTAssertTrue(requests.isEmpty)
    }

    /// Stands in for a screen's marker view.
    private final class Marker {
        var id: ObjectIdentifier { ObjectIdentifier(self) }
    }
}
