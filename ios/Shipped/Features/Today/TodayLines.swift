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
            appsAlreadyOpen: Self.appsAlreadyOpen(model)
        )
    }

    /// Whether the lock's last decision has the apps open now for a reason
    /// other than the goal (`LockOutcome.appsAlreadyOpen(at:)`): then the
    /// lines don't say that meeting it opens them (#410).
    static func appsAlreadyOpen(_ model: AppModel) -> Bool {
        model.deviceMarkers.lastLock?.appsAlreadyOpen(at: model.now) ?? false
    }
}
