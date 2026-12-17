// PracticeUnlockedStep.swift
import SwiftUI

/// Onboarding step 3: the unlock. The dots fly from the lock into a check,
/// with the goal-met haptic, and "Try tomorrow" goes to day two.
struct PracticeUnlockedStep: View {
    let practice: PracticeModel

    @Environment(\.onboarding) private var onboarding
    /// Set once the dots have nearly landed, so the haptic lands with them.
    @State private var unlocked = false

    /// The prototype plays the haptic 400 ms after the page appears.
    private static let hapticDelay: Duration = .milliseconds(400)

    init(practice: PracticeModel = .shared) {
        self.practice = practice
    }

    var body: some View {
        PracticePage(
            isPractice: true,
            headline: practice.distraction.openHeadline,
            shape: .symbol(.check)
        ) {
            PracticeCount(commits: PracticeDay.goal, line: PracticeHint.open.text)
        } action: {
            PracticeButton(
                title: Text("Try tomorrow", tableName: "Practice",
                            comment: "Practice unlock (onboarding step 3): the button that goes to a pretend second day."),
                identifier: "onboarding.continue"
            ) { onboarding.finish() }
        }
        .haptic(.goalMet, trigger: unlocked)
        .task {
            // Arriving here, from either side, starts day two over.
            practice.dayTwoShipped = false
            try? await Task.sleep(for: Self.hapticDelay)
            if !Task.isCancelled { unlocked = true }
        }
    }
}

