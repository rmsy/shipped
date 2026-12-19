// TodayLines.swift
import SwiftUI
import SharedKit

/// Today's two lines under the count, as they sit on the fill. The lines
/// come from Motivation (#125), which picks them for the moment; this is
/// the one place Today asks for them.
struct TodayLinesView: View {
    let count: Int
    let goal: Int
    let isGoalMet: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        MotivationLinesView(
            count: count,
            goal: goal,
            isGoalMet: isGoalMet,
            appsAlreadyOpen: Self.appsAlreadyOpen(lastLock: model.deviceMarkers.lastLock, now: model.now)
        )
    }

    /// Whether the lock's last decision (`DeviceMarkers.lastLock`) left the
    /// apps open at `now` for a reason other than the goal, such as picks
    /// it can't read or a running pass: then meeting the goal opens nothing,
    /// and the lines don't say it will (#410). A decision whose `until` has
    /// passed says nothing about now.
    static func appsAlreadyOpen(lastLock: LockOutcome?, now: Date) -> Bool {
        guard let lastLock, !lastLock.isLocked, lastLock.reason != .goalMet else { return false }
        return lastLock.until.map { $0 > now } ?? true
    }
}
