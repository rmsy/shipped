// NotificationService.swift
import Foundation
import UserNotifications
import SharedKit

/// Runs for every visible push. Applies the push's commits like the app's
/// silent-push handler does, then shows the notification. What it says is
/// #121's.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttempt: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        self.contentHandler = contentHandler
        bestAttempt = (request.content.mutableCopy() as? UNMutableNotificationContent)

        _ = try? PushApplier.apply(userInfo: request.content.userInfo)

        contentHandler(bestAttempt ?? request.content)
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let best = bestAttempt {
            contentHandler(best)
        }
    }
}
