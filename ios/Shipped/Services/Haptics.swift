// Haptics.swift
import SwiftUI

/// The moments Shipped marks with a haptic, and nowhere they would nag
/// (HIG: playing haptics). iOS skips them when the user has turned system
/// haptics off. A ticket that needs another moment adds a case here.
enum Haptic: CaseIterable, Sendable {
    /// The goal is met and the apps unlock.
    case goalMet
    /// The emergency pass starts.
    case passStarted
    /// The first real commit lights Go ship's flame.
    case firstCommit
    /// The goal is promised, in onboarding.
    case promiseMade
    /// A choice changed, such as the goal on its picker.
    case selection

    var feedback: SensoryFeedback {
        switch self {
        case .goalMet: return .success
        case .passStarted: return .impact(weight: .medium)
        case .firstCommit: return .success
        case .promiseMade: return .success
        case .selection: return .selection
        }
    }
}

extension View {
    /// Plays `haptic` each time `trigger` changes.
    func haptic<Trigger: Equatable>(_ haptic: Haptic, trigger: Trigger) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger)
    }
}
