// SetupStepTests.swift
import FamilyControls
import XCTest
import SharedKit
@testable import Shipped

/// What onboarding steps 9 to 11 show and save (#111).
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

    // MARK: Continue on step 11

    /// A new install's model, and iOS, scripted.
    private func newInstall(_ permission: NotificationPermission = .notAsked,
                            answer: Bool = true) -> (NotificationService, ScriptedNotificationSystem) {
        let system = ScriptedNotificationSystem(permission, answer: answer)
        return (NotificationService(model: AppModel(source: FakeStore(.notSetUp)), system: system), system)
    }

    func testAllowingSavesTheChoiceAndThisDeviceNotifies() async throws {
        let (service, system) = newInstall(answer: true)
        XCTAssertNotEqual(service.model.device?.notifyOnThisDevice, true, "Off before the step")
        try await service.chooseInOnboarding(.bigMoments)
        XCTAssertEqual(system.prompts, 1)
        XCTAssertEqual(service.model.settings.notifications.value, .bigMoments)
        XCTAssertEqual(service.model.device?.notifyOnThisDevice, true)
    }

    /// Isaac's ruling of December 18, 2026: declining quiets only this
    /// device, and the choice, which syncs, stays as picked.
    func testDecliningKeepsThePickedChoice() async throws {
        let (service, system) = newInstall(answer: false)
        try await service.chooseInOnboarding(.everyCommit)
        XCTAssertEqual(system.prompts, 1)
        XCTAssertEqual(service.model.settings.notifications.value, .everyCommit)
        XCTAssertEqual(service.model.device?.notifyOnThisDevice, true)
    }

    func testNeverAsksNothingAndIsKeptAsChosen() async throws {
        let (service, system) = newInstall()
        try await service.chooseInOnboarding(.never)
        XCTAssertEqual(system.prompts, 0)
        let saved = service.model.settings.notifications
        XCTAssertEqual(saved.value, .never)
        XCTAssertNotEqual(saved.changedAt, .distantPast, "Stamped as the user's own")
        // Back on the step, Never shows chosen.
        XCTAssertEqual(NotificationStepRules.initialChoice(saved), .never)
        XCTAssertEqual(service.model.device?.notifyOnThisDevice, true)
    }

    /// A choice already saved, from the user's other device: only the
    /// switch changes, and the Worker still hears this device notifies.
    func testKeepingASyncedChoiceStillTellsTheWorker() async throws {
        let (service, system) = newInstall(.allowed)
        try service.model.setSetting(\.notifications, to: .everyCommit)
        try await service.chooseInOnboarding(.everyCommit)
        XCTAssertEqual(service.model.device?.notifyOnThisDevice, true)
        XCTAssertEqual(system.reports, 1)
    }

    func testComingBackForAnotherChoiceDoesntAskAgain() async throws {
        let (service, system) = newInstall(answer: true)
        try await service.chooseInOnboarding(.bigMoments)
        try await service.chooseInOnboarding(.everyCommit)
        XCTAssertEqual(system.prompts, 1)
        XCTAssertEqual(service.model.settings.notifications.value, .everyCommit)
    }

    // MARK: The preview

    func testEveryCommitShowsTheGoalMetAndTheCommitsBeforeIt() {
        let notices = PreviewNotice.notices(for: .everyCommit, goal: 5)
        XCTAssertEqual(notices.map(\.kind), [
            .goalMet, .counted(repo: "worker", count: 4), .counted(repo: "shipped", count: 3),
        ])
        XCTAssertEqual(notices.map(\.age), [0, 60 * 60, 3 * 60 * 60] as [TimeInterval])
    }

    func testEveryCommitNeverCountsBelowOne() {
        XCTAssertEqual(PreviewNotice.notices(for: .everyCommit, goal: 2).map(\.kind),
                       [.goalMet, .counted(repo: "worker", count: 1)])
        XCTAssertEqual(PreviewNotice.notices(for: .everyCommit, goal: 1).map(\.kind), [.goalMet])
    }

    func testBigMomentsShowsTheGoalMetAndYesterdaysStreak() {
        let notices = PreviewNotice.notices(for: .bigMoments, goal: 5)
        XCTAssertEqual(notices.map(\.kind), [.goalMet, .streak(days: 30)])
        XCTAssertEqual(notices.map(\.age), [0, 24 * 60 * 60] as [TimeInterval])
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
        let nothing = try XCTUnwrap(AppPicks.nothing)
        XCTAssertTrue(nothing.isEmpty)
        // What is saved reads back as the same selection.
        XCTAssertTrue(AppPicks.isEmpty(AppPicks.selection(from: nothing.data)))
    }

    func testOnlyRealOrUnreadablePicksCountAsPicks() throws {
        XCTAssertFalse(AppPicks.hasPicks(nil))
        XCTAssertFalse(AppPicks.hasPicks(try XCTUnwrap(AppPicks.nothing).data))
        XCTAssertTrue(AppPicks.hasPicks(Data("not a selection".utf8)))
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
