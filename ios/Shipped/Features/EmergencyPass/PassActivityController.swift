// PassActivityController.swift
import ActivityKit
import Foundation
import SharedKit

/// What using the pass sets off on the device that used it, beyond the
/// store: the Screen Time schedule that locks again at the pass's end, and
/// the Live Activity. Both are best effort: if the schedule can't be
/// registered, the next entry point locks once the end has passed; if Live
/// Activities are off, the screen still shows the time left.
enum PassActivityController {
    @MainActor
    static func passStarted(_ use: PassUse, now: Date) {
        try? PassSchedule.register(use, now: now)
        Task { await startActivity(for: use, now: now) }
    }

    /// Ends the Live Activities of passes that ended by `now`. A pass's
    /// activity turns stale at its end by itself, saying the pass ended;
    /// this takes it off the Lock Screen. The Emergency pass screen calls
    /// it; the app's foreground path will too (#281).
    static func endFinished(at now: Date) async {
        for activity in Activity<PassActivityAttributes>.activities where activity.content.state.endsAt <= now {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Replaces any pass activity with one for `use`. It goes stale at the
    /// pass's end, and its timers stop there.
    private static func startActivity(for use: PassUse, now: Date) async {
        for activity in Activity<PassActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled, use.endsAt > now else { return }
        let content = ActivityContent(state: PassActivityAttributes.ContentState(use), staleDate: use.endsAt)
        _ = try? Activity.request(attributes: PassActivityAttributes(), content: content, pushType: nil)
    }
}
