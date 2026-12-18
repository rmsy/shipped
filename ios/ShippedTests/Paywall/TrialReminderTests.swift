// TrialReminderTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The trial reminder's permission (#313): its step asks through the
/// notification service, which leaves Never as it is, and the reminder
/// itself only reads what iOS allows.
@MainActor
final class TrialReminderTests: XCTestCase {
    private func reminder(reading system: ScriptedNotificationSystem) -> TrialReminder {
        .reading({ system }, add: { _, _ in }, cancel: {})
    }

    /// A user on Never, after a trial purchase.
    private func modelOnNever() throws -> AppModel {
        let model = AppModel(source: FakeStore(.threeOfFive))
        try model.setSetting(\.notifications, to: .never)
        return model
    }

    func testTheReminderReadsButNeverAsks() async {
        for permission in [NotificationPermission.notAsked, .allowed, .denied] {
            let system = ScriptedNotificationSystem(permission)
            let reminder = reminder(reading: system)
            let read = await reminder.permission()
            let allowed = await reminder.askPermission()
            XCTAssertEqual(read, permission)
            XCTAssertEqual(allowed, permission == .allowed, "\(permission)")
            XCTAssertEqual(system.prompts, 0, "\(permission)")
        }
    }

    /// "Allow notifications" on the reminder's step, as `PaywallScreen`
    /// runs it: the service asks, then the model reads the answer.
    func testTheStepsAskLeavesNeverAsItIs() async throws {
        for answer in [true, false] {
            let model = try modelOnNever()
            let stamp = model.settings.notifications.changedAt
            let system = ScriptedNotificationSystem(.notAsked, answer: answer)
            _ = await NotificationService(model: model, system: system).askForTrialReminder()
            let allowed = await reminder(reading: system).askPermission()
            XCTAssertEqual(allowed, answer)
            XCTAssertEqual(system.prompts, 1)
            XCTAssertEqual(model.settings.notifications.value, .never, "answer \(answer)")
            XCTAssertEqual(model.settings.notifications.changedAt, stamp, "answer \(answer)")
        }
    }
}
