// TrialReminder.swift
// The one local notification that says the free trial is about to end.
// The subscription service schedules it for whatever trial it records.
import Foundation
import UserNotifications

/// Schedules and cancels the trial reminder, and reads whether iOS lets it
/// show. Nothing here asks iOS: the reminder's step asks through
/// `NotificationService.askForTrialReminder()`. Its parts are closures so
/// tests and fixtures can stand in for the notification center.
struct TrialReminder: Sendable {
    typealias Permission = NotificationPermission

    /// The reminder comes this many days before the trial ends.
    static let daysBefore = 2
    static let identifier = "me.isaacmoore.shipped.trialReminder"

    var permission: @MainActor @Sendable () async -> Permission
    /// True if notifications are allowed now, once the reminder's step has
    /// been answered. The step asks through the notification service
    /// first (`PaywallScreen`), so the live one only reads.
    var askPermission: @MainActor @Sendable () async -> Bool
    /// Replaces any reminder with one at `date` saying `body`.
    var add: @MainActor @Sendable (_ date: Date, _ body: String) async -> Void
    var cancel: @MainActor @Sendable () -> Void

    /// When the reminder for a trial ending at `trialEndsAt` comes: two days
    /// before, or nil if that has passed (a sandbox trial lasts minutes).
    static func date(trialEndsAt: Date, now: Date, calendar: Calendar = .current) -> Date? {
        guard let date = calendar.date(byAdding: .day, value: -daysBefore, to: trialEndsAt), date > now else {
            return nil
        }
        return date
    }

    /// Schedules the reminder for a trial ending at `trialEndsAt`, naming
    /// `offer`'s price when it is known. The caller checks permission
    /// first: this never asks.
    @MainActor
    func schedule(trialEndsAt: Date, offer: PlanOffer?, now: Date) async {
        guard let date = Self.date(trialEndsAt: trialEndsAt, now: now) else { return }
        await add(date, PaywallText.reminderBody(offer))
    }
}

extension TrialReminder {
    /// Reads the permission from `system`, as the notification service
    /// does, and asks nothing; `add` and `cancel` as given.
    static func reading(_ system: @escaping @MainActor @Sendable () -> NotificationSystem,
                        add: @escaping @MainActor @Sendable (_ date: Date, _ body: String) async -> Void,
                        cancel: @escaping @MainActor @Sendable () -> Void) -> TrialReminder {
        TrialReminder(permission: { await system().permission() },
                      askPermission: { await system().permission() == .allowed },
                      add: add, cancel: cancel)
    }

    /// Through the notification center, reading the permission from the
    /// notification service's system.
    static let live = TrialReminder.reading(
        { LiveNotificationSystem.shared },
        add: { date, body in
            let content = UNMutableNotificationContent()
            content.body = body
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            let request = UNNotificationRequest(identifier: TrialReminder.identifier, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            // Adding with the same identifier replaces the one before.
            try? await UNUserNotificationCenter.current().add(request)
        },
        cancel: {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [TrialReminder.identifier])
        }
    )

    /// The live reminder, or in a debug build launched with
    /// `-notifications allowed|notAsked|denied`, one that answers that and
    /// touches nothing, so UI tests and screenshots don't depend on what the
    /// simulator was asked before.
    static var current: TrialReminder {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-notifications"), arguments.indices.contains(index + 1),
           !arguments[index + 1].hasPrefix("-") {
            let permission: Permission
            switch arguments[index + 1] {
            case "allowed": permission = .allowed
            case "denied": permission = .denied
            default: permission = .notAsked
            }
            return .fixed(permission)
        }
        #endif
        return .live
    }

    #if DEBUG
    /// Answers `permission`, grants any ask, and schedules nothing.
    static func fixed(_ permission: Permission) -> TrialReminder {
        TrialReminder(permission: { permission }, askPermission: { true }, add: { _, _ in }, cancel: {})
    }
    #endif
}
