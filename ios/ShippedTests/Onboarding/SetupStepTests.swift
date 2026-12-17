// SetupStepTests.swift
import FamilyControls
import XCTest
import SharedKit
@testable import Shipped

/// What onboarding steps 9 to 11 decide and save (#111).
@MainActor
final class SetupStepTests: XCTestCase {
    // MARK: Notifications

    func testOnlyBigMomentsIsChosenUntilTheUserChooses() {
        XCTAssertEqual(NotificationStepRules.initialChoice(.initial(.never)), .bigMoments)
        let chosen = Stamped(NotificationChoice.everyCommit, changedAt: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(NotificationStepRules.initialChoice(chosen), .everyCommit)
        let never = Stamped(NotificationChoice.never, changedAt: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(NotificationStepRules.initialChoice(never), .never)
    }

    func testOnlyAChoiceThatNotifiesAsks() {
        XCTAssertTrue(NotificationStepRules.asksPermission(.everyCommit))
        XCTAssertTrue(NotificationStepRules.asksPermission(.bigMoments))
        XCTAssertFalse(NotificationStepRules.asksPermission(.never))
    }

    func testADeclinedPromptSavesNever() {
        XCTAssertEqual(NotificationStepRules.saved(.everyCommit, permitted: true), .everyCommit)
        XCTAssertEqual(NotificationStepRules.saved(.bigMoments, permitted: true), .bigMoments)
        XCTAssertEqual(NotificationStepRules.saved(.everyCommit, permitted: false), .never)
        XCTAssertEqual(NotificationStepRules.saved(.bigMoments, permitted: false), .never)
        XCTAssertEqual(NotificationStepRules.saved(.never, permitted: nil), .never)
    }

    // MARK: The preview

    func testEveryCommitShowsTheGoalMetAndTheCommitsBeforeIt() {
        let notices = PreviewNotice.notices(for: .everyCommit, goal: 5)
        XCTAssertEqual(notices.map(\.kind), [
            .goalMet, .counted(repo: "worker", count: 4), .counted(repo: "shipped", count: 3),
        ])
        XCTAssertEqual(notices.map(\.age), [0, 60 * 60, 3 * 60 * 60])
    }

    func testEveryCommitNeverCountsBelowOne() {
        XCTAssertEqual(PreviewNotice.notices(for: .everyCommit, goal: 2).map(\.kind),
                       [.goalMet, .counted(repo: "worker", count: 1)])
        XCTAssertEqual(PreviewNotice.notices(for: .everyCommit, goal: 1).map(\.kind), [.goalMet])
    }

    func testBigMomentsShowsTheGoalMetAndYesterdaysStreak() {
        let notices = PreviewNotice.notices(for: .bigMoments, goal: 5)
        XCTAssertEqual(notices.map(\.kind), [.goalMet, .streak(days: 30)])
        XCTAssertEqual(notices.map(\.age), [0, 24 * 60 * 60])
    }

    func testNeverShowsNothing() {
        XCTAssertEqual(PreviewNotice.notices(for: .never, goal: 5), [])
    }

    func testAgesReadAsANotificationSaysThem() {
        XCTAssertFalse(PreviewNotice(kind: .goalMet, age: 0).ageText.isEmpty)
        XCTAssertNotEqual(PreviewNotice(kind: .goalMet, age: 0).ageText,
                          PreviewNotice(kind: .goalMet, age: 24 * 60 * 60).ageText)
    }

    // MARK: Picks

    func testNothingPickedIsEmpty() throws {
        let nothing = try XCTUnwrap(AppPicks(FamilyActivitySelection()))
        XCTAssertTrue(nothing.isEmpty)
        // What is saved reads back as the same selection.
        XCTAssertTrue(AppPicks.isEmpty(AppPicks.selection(from: nothing.data)))
    }

    func testUnreadablePicksOpenThePickerEmpty() {
        XCTAssertTrue(AppPicks.isEmpty(AppPicks.selection(from: nil)))
        XCTAssertTrue(AppPicks.isEmpty(AppPicks.selection(from: Data("not a selection".utf8))))
    }

    // MARK: Saving

    func testSavingChangesTheDeviceAndTheSettings() throws {
        let model = AppModel(source: FakeStore(.notSetUp))
        try model.updateDevice { $0.screenTimeAllowed = true }
        try model.updateSettings { $0.notifications = Stamped(.everyCommit, changedAt: model.source.now) }
        XCTAssertEqual(model.device?.screenTimeAllowed, true)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    func testSavingWithNoDeviceThrows() {
        var data = AppSnapshot.empty
        data.device = nil
        let now = Fixture.now(in: .current)
        let model = AppModel(source: FakeStore(data, now: now, timeZone: .current))
        XCTAssertThrowsError(try model.updateDevice { $0.screenTimeAllowed = true })
    }
}
