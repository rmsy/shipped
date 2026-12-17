// ShieldActionExtension.swift
import Foundation
import ManagedSettings
import SharedKit

/// The shield's one button: quietly catch up from the Worker's log, then
/// decide the lock afresh. Dismiss the shield if apps are now unlocked.
final class ShieldActionExtension: ShieldActionDelegate {
    override func handle(action: ShieldAction,
                         for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        perform(completion: completionHandler)
    }

    override func handle(action: ShieldAction,
                         for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        perform(completion: completionHandler)
    }

    override func handle(action: ShieldAction,
                         for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        perform(completion: completionHandler)
    }

    private func perform(completion: @escaping (ShieldActionResponse) -> Void) {
        Task {
            _ = try? await CatchUp.run()
            let outcome = try? LockEnforcer.run(.shieldButton)
            completion(outcome.map { $0.isLocked ? .defer : .close } ?? .defer)
        }
    }
}
