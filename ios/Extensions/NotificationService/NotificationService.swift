// NotificationService.swift
import Foundation
import UserNotifications
import SharedKit

/// Handles alert-style notifications (future path). For the silent-push flow
/// the main app's `didReceiveRemoteNotification` is the primary handler; this
/// extension exists so the push payload can be mutated before being shown
/// once/if an alert variant is introduced.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttempt: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        self.contentHandler = contentHandler
        bestAttempt = (request.content.mutableCopy() as? UNMutableNotificationContent)

        guard let best = bestAttempt else {
            contentHandler(request.content)
            return
        }

        if let ev = EventDescriptor.decode(fromUserInfo: request.content.userInfo) {
            let storage = AppGroupStorage()
            let dedup = DedupRing(defaults: storage.underlyingDefaults)
            if dedup.remember(ev.id), let login = storage.userLogin {
                let boundary = GitHubClient.mostRecentResetBoundary(
                    resetMinutesPastMidnight: storage.resetTimeOfDayMinutes
                )
                var progress = storage.dailyProgress
                if progress.date != boundary {
                    progress.reset(at: boundary)
                }
                _ = EventApplier.apply(
                    ev,
                    goal: storage.goal,
                    filter: storage.filter,
                    progress: &progress,
                    userLogin: login
                )
                storage.dailyProgress = progress
                ShieldController().sync(storage: storage)
            }
        }

        contentHandler(best)
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let best = bestAttempt {
            contentHandler(best)
        }
    }
}
