// NotificationServiceTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The notification choice and this device's switch: when Apple's prompt
/// shows, that declining it or iOS having them off saves nothing else, and
/// which changes tell the Worker here.
@MainActor
final class NotificationServiceTests: XCTestCase {
    /// A device that notifies, on Only big moments, unless changed.
    private func model(choice: NotificationChoice = .bigMoments, notifiesHere: Bool = true) throws -> AppModel {
        let store = FakeStore(.threeOfFive)
        let model = AppModel(source: store)
        try model.setSetting(\.notifications, to: choice)
        try model.changeDevice { $0.notifyOnThisDevice = notifiesHere }
        return model
    }

    // MARK: Choosing a style

    func testANotifyingStyleAsksFirstWhenIOSHasntAsked() async throws {
        let model = try model(choice: .never)
        let system = ScriptedNotificationSystem(.notAsked, answer: true)
        let permission = try await NotificationService(model: model, system: system).choose(.everyCommit)
        XCTAssertEqual(system.asks, 1)
        XCTAssertEqual(permission, .allowed)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    /// The style is synced: declining here leaves the user's other devices
    /// notifying, and Notifications says this one won't.
    func testDecliningThePromptStillSavesTheStyle() async throws {
        let model = try model(choice: .never)
        let system = ScriptedNotificationSystem(.notAsked, answer: false)
        let permission = try await NotificationService(model: model, system: system).choose(.bigMoments)
        XCTAssertEqual(permission, .denied)
        XCTAssertEqual(model.settings.notifications.value, .bigMoments)
    }

    func testOffInIOSAStyleSavesWithoutAsking() async throws {
        let model = try model(choice: .never)
        let system = ScriptedNotificationSystem(.denied)
        let permission = try await NotificationService(model: model, system: system).choose(.everyCommit)
        XCTAssertEqual(permission, .denied)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    func testNeverAsksNothing() async throws {
        let model = try model()
        let system = ScriptedNotificationSystem(.notAsked)
        try await NotificationService(model: model, system: system).choose(.never)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.settings.notifications.value, .never)
    }

    func testAllowedSavesWithoutAsking() async throws {
        let model = try model()
        let system = ScriptedNotificationSystem(.allowed)
        try await NotificationService(model: model, system: system).choose(.everyCommit)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    func testWithTheSwitchOffAStyleSavesWithoutAsking() async throws {
        let model = try model(choice: .never, notifiesHere: false)
        let system = ScriptedNotificationSystem(.notAsked)
        try await NotificationService(model: model, system: system).choose(.everyCommit)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    // MARK: The switch

    func testTurningTheSwitchOnAsksForANotifyingStyle() async throws {
        let model = try model(notifiesHere: false)
        let system = ScriptedNotificationSystem(.notAsked, answer: true)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
        XCTAssertEqual(system.asks, 1)
        XCTAssertEqual(model.device?.notifyOnThisDevice, true)
    }

    func testDecliningStillSavesTheSwitchAndLeavesTheStyle() async throws {
        let model = try model(notifiesHere: false)
        let system = ScriptedNotificationSystem(.notAsked, answer: false)
        let permission = try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
        XCTAssertEqual(permission, .denied)
        XCTAssertEqual(model.device?.notifyOnThisDevice, true)
        XCTAssertEqual(model.settings.notifications.value, .bigMoments, "Other devices keep notifying")
    }

    func testOffInIOSTheSwitchTurnsOnWithoutAsking() async throws {
        let model = try model(notifiesHere: false)
        let system = ScriptedNotificationSystem(.denied)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.device?.notifyOnThisDevice, true)
    }

    func testTurningTheSwitchOnForNeverAsksNothing() async throws {
        let model = try model(choice: .never, notifiesHere: false)
        let system = ScriptedNotificationSystem(.notAsked)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.device?.notifyOnThisDevice, true)
    }

    func testTurningTheSwitchOffNeverAsks() async throws {
        let model = try model()
        let system = ScriptedNotificationSystem(.notAsked)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(false)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.device?.notifyOnThisDevice, false)
    }

    // MARK: Off in iOS

    /// Only this device goes quiet: nothing saved changes, so the user's
    /// other devices keep the synced style.
    func testReadingThePermissionChangesNothing() async throws {
        for permission in [NotificationPermission.denied, .allowed, .notAsked] {
            let model = try model()
            let system = ScriptedNotificationSystem(permission)
            let read = await NotificationService(model: model, system: system).permission()
            XCTAssertEqual(read, permission)
            XCTAssertEqual(model.settings.notifications.value, .bigMoments, "\(permission)")
            XCTAssertEqual(model.device?.notifyOnThisDevice, true, "\(permission)")
            XCTAssertEqual(system.asks, 0)
        }
    }

    // MARK: The trial reminder

    func testTheTrialReminderAsksButLeavesNeverOnNever() async throws {
        let model = try model(choice: .never)
        let system = ScriptedNotificationSystem(.notAsked, answer: true)
        let allowed = await NotificationService(model: model, system: system).askForTrialReminder()
        XCTAssertTrue(allowed)
        XCTAssertEqual(system.asks, 1)
        XCTAssertEqual(model.settings.notifications.value, .never)
    }

    func testTheTrialReminderDoesntAskAgain() async throws {
        let model = try model(choice: .never)
        for permission in [NotificationPermission.allowed, .denied] {
            let system = ScriptedNotificationSystem(permission)
            let allowed = await NotificationService(model: model, system: system).askForTrialReminder()
            XCTAssertEqual(allowed, permission == .allowed)
            XCTAssertEqual(system.asks, 0)
        }
    }

    /// The reminder's step on a dead connection (#488): it ends, and the
    /// reminder is scheduled, while the report still waits for the Worker.
    func testTheTrialReminderDoesntWaitForTheWorker() async throws {
        let system = ScriptedNotificationSystem(.notAsked, answer: true)
        system.holdsReports = true
        let reported = expectation(description: "The Worker is being told")
        system.onReport = { reported.fulfill() }
        let service = NotificationService(model: try model(choice: .never), system: system)
        var reminds = 0
        let paywall = PaywallModel(backend: FixtureBackend(), reminder: .fixed(.notAsked),
                                   record: { _ in }, remind: { reminds += 1 })
        let bought = await paywall.subscribe(choice: .never)
        XCTAssertEqual(bought, .askForReminder)

        let ended = expectation(description: "The step ended")
        Task {
            let next = await paywall.allowReminder(asking: service)
            XCTAssertEqual(next, .finish)
            ended.fulfill()
        }
        await fulfillment(of: [ended, reported], timeout: 5)
        XCTAssertEqual(reminds, 1)
        XCTAssertFalse(paywall.isAskingForReminder)
        system.releaseReports()
    }

    // MARK: Telling the Worker

    /// A style saves through the store, which tells the Worker; the switch
    /// and the reminder's ask tell it here. A change in iOS Settings is left
    /// to the catch-up on foreground.
    func testTheSwitchAndTheReminderTellTheWorker() async throws {
        let model = try model()
        let system = ScriptedNotificationSystem(.allowed)
        let service = NotificationService(model: model, system: system)
        try await service.choose(.everyCommit)
        _ = await service.permission()
        XCTAssertEqual(system.reports, 0)
        try await service.setNotifyOnThisDevice(false)
        XCTAssertEqual(system.reports, 1)
        let reported = expectation(description: "The reminder's ask is reported")
        system.onReport = { reported.fulfill() }
        _ = await service.askForTrialReminder()
        await fulfillment(of: [reported], timeout: 5)
        XCTAssertEqual(system.reports, 2)
    }

    func testAFailedSaveThrowsAndTellsNothing() async throws {
        let model = AppModel(source: FakeStore(.empty, now: Fixture.now(in: .current), timeZone: .current))
        XCTAssertNil(model.device, "No device setup yet")
        let system = ScriptedNotificationSystem(.allowed)
        do {
            try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
            XCTFail("expected the save to fail")
        } catch is AppModel.NoDeviceSetup {}
        XCTAssertEqual(system.reports, 0)
    }

    // MARK: The rules

    func testAsksOnlyForANotifyingStyleOnThisDeviceWhenNotAsked() {
        XCTAssertTrue(NotificationRules.asks(for: .everyCommit, notifyOnThisDevice: true, permission: .notAsked))
        XCTAssertTrue(NotificationRules.asks(for: .bigMoments, notifyOnThisDevice: true, permission: .notAsked))
        XCTAssertFalse(NotificationRules.asks(for: .never, notifyOnThisDevice: true, permission: .notAsked))
        XCTAssertFalse(NotificationRules.asks(for: .everyCommit, notifyOnThisDevice: false, permission: .notAsked))
        XCTAssertFalse(NotificationRules.asks(for: .everyCommit, notifyOnThisDevice: true, permission: .allowed))
        XCTAssertFalse(NotificationRules.asks(for: .everyCommit, notifyOnThisDevice: true, permission: .denied))
    }

    func testFlagsOffInIOSOnlyWhenThisDeviceWouldOtherwiseNotify() {
        func flags(_ choice: NotificationChoice, notifies: Bool = true, _ permission: NotificationPermission) -> Bool {
            NotificationRules.flagsOffInIOS(choice: choice, notifyOnThisDevice: notifies, permission: permission)
        }
        XCTAssertTrue(flags(.bigMoments, .denied))
        XCTAssertTrue(flags(.everyCommit, .denied))
        XCTAssertFalse(flags(.never, .denied))
        XCTAssertFalse(flags(.bigMoments, notifies: false, .denied))
        XCTAssertFalse(flags(.bigMoments, .allowed))
        XCTAssertFalse(flags(.bigMoments, .notAsked))
    }
}
