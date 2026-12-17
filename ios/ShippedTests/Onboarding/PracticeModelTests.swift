// PracticeModelTests.swift
import SwiftUI
import UIKit
import XCTest
import SharedKit
@testable import Shipped

final class PracticeDayTests: XCTestCase {
    func testThreeCommitsMeetThePracticeGoal() {
        var day = PracticeDay()
        XCTAssertEqual(day.commits, 0)
        XCTAssertEqual(day.fill, 0)
        XCTAssertEqual(day.hint, .start)
        XCTAssertFalse(day.isMet)

        XCTAssertTrue(day.ship())
        XCTAssertEqual(day.hint, .twoMore)
        XCTAssertEqual(day.fill, 1.0 / 3, accuracy: 1e-9)
        XCTAssertTrue(day.ship())
        XCTAssertEqual(day.hint, .oneMore)
        XCTAssertEqual(day.remaining, 1)
        XCTAssertTrue(day.ship())
        XCTAssertTrue(day.isMet)
        XCTAssertEqual(day.fill, 1)
        XCTAssertEqual(day.hint, .open)
    }

    func testATapAfterTheGoalCountsNothing() {
        var day = PracticeDay(commits: 3)
        XCTAssertFalse(day.ship())
        XCTAssertEqual(day.commits, 3)
    }

    func testCountsOutsideTheGoalAreClamped() {
        XCTAssertEqual(PracticeDay(commits: -2).commits, 0)
        XCTAssertEqual(PracticeDay(commits: 9).commits, PracticeDay.goal)
    }

    func testDayTwoOpensOneShort() {
        let day = PracticeDay(commits: PracticeDay.goal - 1)
        XCTAssertEqual(day.hint, .oneMore)
    }
}

final class PracticeDistractionTests: XCTestCase {
    func testTheBoardsFourChoicesInOrder() {
        XCTAssertEqual(PracticeDistraction.allCases, [.socialFeeds, .videos, .groupChats, .games])
        XCTAssertEqual(PracticeDistraction.allCases.map(\.symbol), [.heart, .video, .chat, .game])
    }

    @MainActor
    func testANewPracticeStartsOnSocialFeedsWithDayTwoAhead() {
        let practice = PracticeModel()
        XCTAssertEqual(practice.distraction, .socialFeeds)
        XCTAssertFalse(practice.dayTwoShipped)
    }
}

/// The practice is pretend: its pages read and write nothing in the store.
@MainActor
final class PracticeLeavesTheStoreTests: XCTestCase {
    func testShowingEveryPracticePageChangesNothing() throws {
        let store = FakeStore(.notSetUp)
        let model = AppModel(source: store)
        let before = store.snapshot
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: frame)
        window.frame = frame
        window.isHidden = false
        defer { window.isHidden = true }

        let practice = PracticeModel()
        // Step 3 waits out its haptic's delay; the others need a turn.
        let pages: [(AnyView, TimeInterval)] = [
            (AnyView(DistractionsStep(practice: practice)), 0.05),
            (AnyView(PracticeLockedStep(practice: practice)), 0.05),
            (AnyView(PracticeUnlockedStep(practice: practice)), 0.5),
            (AnyView(PracticeDayTwoStep(practice: practice)), 0.05),
        ]
        for (page, wait) in pages {
            window.rootViewController = UIHostingController(rootView: page.environment(model))
            window.rootViewController?.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(wait))
        }
        practice.distraction = .games
        practice.dayTwoShipped = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        XCTAssertEqual(store.snapshot, before)
        XCTAssertEqual(try store.load(), before)
    }
}
