// TrialReminder.swift
// The one local notification that says the free trial is about to end.
// The subscription service schedules it for whatever trial it records.
import Foundation
import UserNotifications

/// Schedules and cancels the trial reminder, and asks for permission to
/// show it. Its parts are closures so tests and fixtures can stand in for
/// the notification center.
struct TrialReminder: Sendable {
    enum Permission: Sendable {
        case allowed
        case notAsked
        case denied
    }

    /// The reminder comes this many days before the trial ends.
    static let daysBefore = 2
    static let identifier = "me.isaacmoore.shipped.trialReminder"

    var permission: @MainActor @Sendable () async -> Permission
    /// Asks iOS; true if notifications are allowed now.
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
    /// Through the notification center.
    static let live = TrialReminder(
        permission: {
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: return .allowed
            case .notDetermined: return .notAsked
            case .denied: return .denied
            @unknown default: return .denied
            }
        },
        askPermission: {
            (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        },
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
