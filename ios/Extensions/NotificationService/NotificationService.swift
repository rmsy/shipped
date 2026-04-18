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

        // Try to apply an event descriptor if the payload carries one.
        if let ev = decodeEvent(from: request.content.userInfo) {
            let storage = AppGroupStorage()
            let dedup = DedupRing(defaults: storage.underlyingDefaults)
            if dedup.remember(ev.id), let login = storage.userLogin {
                var progress = storage.dailyProgress
                if !progress.isSameLocalDay(as: Date()) {
                    progress.reset(to: Date())
                }
                _ = EventApplier.apply(
                    ev,
                    goal: storage.goal,
                    filter: storage.filter,
                    progress: &progress,
                    userLogin: login
                )
                storage.dailyProgress = progress
                if GoalEvaluator.isMet(goal: storage.goal, progress: progress) {
                    ShieldController().clear()
                }
            }
        }

        contentHandler(best)
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let best = bestAttempt {
            contentHandler(best)
        }
    }

    private func decodeEvent(from userInfo: [AnyHashable: Any]) -> EventDescriptor? {
        guard let ev = userInfo["ev"] else { return nil }
        do {
            let data = try JSONSerialization.data(withJSONObject: ev)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(EventDescriptor.self, from: data)
        } catch {
            return nil
        }
    }
}
