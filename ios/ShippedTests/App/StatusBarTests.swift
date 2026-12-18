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
        let screen = ObjectIdentifier(Int.self), cover = ObjectIdentifier(String.self)
        var requests = StatusBarRequests()
        requests.set(.light, for: screen)
        requests.set(.dark, for: cover)
        XCTAssertEqual(requests.background, .dark)

        // The screen below changing its own doesn't take over.
        requests.set(nil, for: screen)
        XCTAssertEqual(requests.background, .dark)

        requests.remove(cover)
        XCTAssertNil(requests.background)
        XCTAssertFalse(requests.isEmpty)
    }

    func testALaterScreenAskingForTheSystemsOwnWins() {
        let screen = ObjectIdentifier(Int.self), cover = ObjectIdentifier(String.self)
        var requests = StatusBarRequests()
        requests.set(.light, for: screen)
        requests.set(nil, for: cover)
        XCTAssertNil(requests.background)

        requests.remove(cover)
        XCTAssertEqual(requests.background, .light)
    }

    func testAChangeAppliesInPlace() {
        let screen = ObjectIdentifier(Int.self)
        var requests = StatusBarRequests()
        requests.set(.light, for: screen)
        requests.set(.dark, for: screen)
        XCTAssertEqual(requests.background, .dark)

        requests.remove(screen)
        XCTAssertTrue(requests.isEmpty)
    }
}
