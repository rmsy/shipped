// PracticeLockedStep.swift
import SwiftUI

/// Onboarding step 2: the pretend lock. Each tap ships a practice commit:
/// the lock's dots fill a third, a ripple runs through them and the count
/// goes up. The third opens the step after. Nothing is recorded.
struct PracticeLockedStep: View {
    let practice: PracticeModel

    @Environment(\.onboarding) private var onboarding
    /// Starts at 0 each time the step shows, coming back to it too.
    @State private var day = PracticeDay()
    @State private var ripple: DotRipple?

    init(practice: PracticeModel = .shared) {
        self.practice = practice
    }

    var body: some View {
        PracticePage(
            isPractice: true,
            headline: practice.distraction.lockedHeadline,
            shape: .lock(fill: day.fill),
            ripple: ripple
        ) {
            PracticeCount(commits: day.commits, line: day.hint.text)
        } action: {
            PracticeButton(
                title: Text("Ship a test commit", tableName: "Practice",
                            comment: "Practice lock (onboarding step 2): the button that ships one pretend commit."),
                identifier: "practice.ship",
                action: ship
            )
        }
    }

    private func ship() {
        guard day.ship() else { return }
        ripple = .commit()
        PracticeCount.announce(day.commits)
        if day.isMet { onboarding.finish() }
    }
}

