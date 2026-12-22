// ShieldActionExtension.swift
import Foundation
import ManagedSettings
import SharedKit

/// The shield's one button, for a picked app, category or website alike.
/// `ShieldButton` (SharedKit) quietly catches up and decides the lock; this
/// only tells the system what follows.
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
            completion(Self.response(to: await ShieldButton.press()))
        }
    }

    private static func response(to press: ShieldButton.Press) -> ShieldActionResponse {
        switch press {
        case .appOpens:
            // The decision took the shield down, so the app is there.
            return .none
        case .closeApp:
            return .close
        case .openShipped:
            // `ShieldButton.canOpenShipped` answers by the same two checks,
            // so this is reached only where the response exists.
            #if compiler(>=6.4)
            if #available(iOS 26.5, *) { return .openParentalControlsApp }
            #endif
            return .close
        }
    }
}
