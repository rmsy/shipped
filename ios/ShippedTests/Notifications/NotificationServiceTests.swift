// NotificationServiceTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The notification choice and this device's switch: when Apple's prompt
/// shows, what declining it saves, following iOS when it turns
/// notifications off, and which changes tell the Worker here.
@MainActor
final class NotificationServiceTests: XCTestCase {
    /// iOS, scripted: a permission, and the answer its prompt gives.
    private final class ScriptedSystem: NotificationSystem {
        var current: NotificationPermission
        var answer: Bool
        var lastSeen: NotificationPermission?
        private(set) var asks = 0
        private(set) var reports = 0

        init(_ permission: NotificationPermission, answer: Bool = true) {
            current = permission
            self.answer = answer
        }

        func permission() async -> NotificationPermission { current }

        func ask() async -> Bool {
            asks += 1
            guard current == .notAsked else { return current == .allowed }
            current = answer ? .allowed : .denied
            return answer
        }

        func reportState() async { reports += 1 }
    }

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
        let system = ScriptedSystem(.notAsked, answer: true)
        let permission = try await NotificationService(model: model, system: system).choose(.everyCommit)
        XCTAssertEqual(system.asks, 1)
        XCTAssertEqual(permission, .allowed)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    func testDecliningThePromptSavesNever() async throws {
        let model = try model(choice: .never)
        let system = ScriptedSystem(.notAsked, answer: false)
        let permission = try await NotificationService(model: model, system: system).choose(.bigMoments)
        XCTAssertEqual(permission, .denied)
        XCTAssertEqual(model.settings.notifications.value, .never)
    }

    func testNeverAsksNothing() async throws {
        let model = try model()
        let system = ScriptedSystem(.notAsked)
        try await NotificationService(model: model, system: system).choose(.never)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.settings.notifications.value, .never)
    }

    func testAllowedSavesWithoutAsking() async throws {
        let model = try model()
        let system = ScriptedSystem(.allowed)
        try await NotificationService(model: model, system: system).choose(.everyCommit)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    func testWithTheSwitchOffAStyleSavesWithoutAsking() async throws {
        let model = try model(choice: .never, notifiesHere: false)
        let system = ScriptedSystem(.notAsked)
        try await NotificationService(model: model, system: system).choose(.everyCommit)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    // MARK: The switch

    func testTurningTheSwitchOnAsksForANotifyingStyle() async throws {
        let model = try model(notifiesHere: false)
        let system = ScriptedSystem(.notAsked, answer: true)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
        XCTAssertEqual(system.asks, 1)
        XCTAssertEqual(model.device?.notifyOnThisDevice, true)
    }

    func testDecliningLeavesTheSwitchOffAndTheStyleAsItWas() async throws {
        let model = try model(notifiesHere: false)
        let system = ScriptedSystem(.notAsked, answer: false)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
        XCTAssertEqual(model.device?.notifyOnThisDevice, false)
        XCTAssertEqual(model.settings.notifications.value, .bigMoments, "Other devices keep notifying")
    }

    func testTurningTheSwitchOnForNeverAsksNothing() async throws {
        let model = try model(choice: .never, notifiesHere: false)
        let system = ScriptedSystem(.notAsked)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(true)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.device?.notifyOnThisDevice, true)
    }

    func testTurningTheSwitchOffNeverAsks() async throws {
        let model = try model()
        let system = ScriptedSystem(.notAsked)
        try await NotificationService(model: model, system: system).setNotifyOnThisDevice(false)
        XCTAssertEqual(system.asks, 0)
        XCTAssertEqual(model.device?.notifyOnThisDevice, false)
    }

    // MARK: Following iOS

    func testOffInIOSQuietlyMakesTheStyleNever() async throws {
        let model = try model()
        let system = ScriptedSystem(.denied)
        let permission = await NotificationService(model: model, system: system).follow()
        XCTAssertEqual(permission, .denied)
        XCTAssertEqual(model.settings.notifications.value, .never)
        XCTAssertEqual(system.asks, 0)
    }

    func testBackOnInIOSDoesntRestoreTheOldStyle() async throws {
        let model = try model()
        let system = ScriptedSystem(.denied)
        let service = NotificationService(model: model, system: system)
        await service.follow()
        system.current = .allowed
        await service.follow()
        XCTAssertEqual(model.settings.notifications.value, .never)
    }

    /// Acted on once: a style picked on another device afterwards syncs
    /// in and stays, though iOS still has them off here.
    func testOffInIOSMakesNeverOnlyOnce() async throws {
        let model = try model()
        let service = NotificationService(model: model, system: ScriptedSystem(.denied))
        await service.follow()
        XCTAssertEqual(model.settings.notifications.value, .never)
        try model.setSetting(\.notifications, to: .everyCommit)
        await service.follow()
        XCTAssertEqual(model.settings.notifications.value, .everyCommit)
    }

    func testOffInIOSAgainAfterBackOnMakesNeverAgain() async throws {
        let model = try model()
        let system = ScriptedSystem(.denied)
        let service = NotificationService(model: model, system: system)
        await service.follow()
        system.current = .allowed
        await service.follow()
        try model.setSetting(\.notifications, to: .bigMoments)
        system.current = .denied
        await service.follow()
        XCTAssertEqual(model.settings.notifications.value, .never)
    }

    func testOffInIOSOnADeviceThatDoesntNotifyLeavesTheStyle() async throws {
        let model = try model(notifiesHere: false)
        await NotificationService(model: model, system: ScriptedSystem(.denied)).follow()
        XCTAssertEqual(model.settings.notifications.value, .bigMoments)
    }

    func testAllowedOrNotAskedLeavesTheStyle() async throws {
        for permission in [NotificationPermission.allowed, .notAsked] {
            let model = try model()
            await NotificationService(model: model, system: ScriptedSystem(permission)).follow()
            XCTAssertEqual(model.settings.notifications.value, .bigMoments, "\(permission)")
        }
    }

    // MARK: The trial reminder

    func testTheTrialReminderAsksButLeavesNeverOnNever() async throws {
        let model = try model(choice: .never)
        let system = ScriptedSystem(.notAsked, answer: true)
        let allowed = await NotificationService(model: model, system: system).askForTrialReminder()
        XCTAssertTrue(allowed)
        XCTAssertEqual(system.asks, 1)
        XCTAssertEqual(model.settings.notifications.value, .never)

        // Allowed only for the reminder: the next open leaves Never alone too.
        await NotificationService(model: model, system: system).follow()
        XCTAssertEqual(model.settings.notifications.value, .never)
    }

    func testTheTrialReminderDoesntAskAgain() async throws {
        let model = try model(choice: .never)
        for permission in [NotificationPermission.allowed, .denied] {
            let system = ScriptedSystem(permission)
            let allowed = await NotificationService(model: model, system: system).askForTrialReminder()
            XCTAssertEqual(allowed, permission == .allowed)
            XCTAssertEqual(system.asks, 0)
        }
    }

    // MARK: Telling the Worker

    /// A style saves through the store, which tells the Worker; the switch
    /// and the reminder's ask tell it here. Following iOS on open leaves it
    /// to the catch-up.
    func testTheSwitchAndTheReminderTellTheWorker() async throws {
        let model = try model()
        let system = ScriptedSystem(.allowed)
        let service = NotificationService(model: model, system: system)
        try await service.choose(.everyCommit)
        await service.follow()
        XCTAssertEqual(system.reports, 0)
        try await service.setNotifyOnThisDevice(false)
        XCTAssertEqual(system.reports, 1)
        _ = await service.askForTrialReminder()
        XCTAssertEqual(system.reports, 2)
    }

    func testAFailedSaveThrowsAndTellsNothing() async throws {
        let model = AppModel(source: FakeStore(.empty, now: Fixture.now(in: .current), timeZone: .current))
        XCTAssertNil(model.device, "No device setup yet")
        let system = ScriptedSystem(.allowed)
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

    func testOnlyIOSJustTurningThemOffOnADeviceThatNotifiesMakesNever() {
        func after(_ choice: NotificationChoice, notifies: Bool = true, _ permission: NotificationPermission,
                   lastSeen: NotificationPermission? = .allowed) -> NotificationChoice? {
            NotificationRules.choiceAfterIOS(choice, notifyOnThisDevice: notifies, permission: permission,
                                             lastSeen: lastSeen)
        }
        XCTAssertEqual(after(.bigMoments, .denied), .never)
        XCTAssertEqual(after(.everyCommit, .denied, lastSeen: nil), .never, "First look")
        XCTAssertNil(after(.bigMoments, .denied, lastSeen: .denied), "Already acted on")
        XCTAssertNil(after(.never, .denied))
        XCTAssertNil(after(.bigMoments, notifies: false, .denied))
        XCTAssertNil(after(.bigMoments, .allowed))
        XCTAssertNil(after(.bigMoments, .notAsked))
    }
}
