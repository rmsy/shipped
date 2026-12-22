// TrialReminderTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The trial reminder's permission (#313, #429): its step asks through the
/// notification service, which leaves Never as it is.
@MainActor
final class TrialReminderTests: XCTestCase {
    /// A user on Never, after a trial purchase.
    private func modelOnNever() throws -> AppModel {
        let model = AppModel(source: FakeStore(.threeOfFive))
        try model.setSetting(\.notifications, to: .never)
        return model
    }

    /// "Allow notifications" on the reminder's step, as the screens
    /// run it: iOS asks once, and only a yes has the reminder scheduled.
    func testTheStepsAskLeavesNeverAsItIs() async throws {
        for answer in [true, false] {
            let model = try modelOnNever()
            let stamp = model.settings.notifications.changedAt
            let system = ScriptedNotificationSystem(.notAsked, answer: answer)
            var reminds = 0
            let paywall = PaywallModel(backend: FixtureBackend(), reminder: .fixed(.notAsked),
                                       record: { _ in }, remind: { reminds += 1 })
            let next = await paywall.allowReminder(asking: NotificationService(model: model, system: system))
            XCTAssertEqual(next, .finish)
            XCTAssertEqual(system.prompts, 1)
            XCTAssertEqual(reminds, answer ? 1 : 0, "answer \(answer)")
            XCTAssertEqual(model.settings.notifications.value, .never, "answer \(answer)")
            XCTAssertEqual(model.settings.notifications.changedAt, stamp, "answer \(answer)")
        }
    }
}
