// PracticeDayTwoStep.swift
import SwiftUI

/// Onboarding step 4: a pretend second day. It opens locked at 2 of 3
/// commits; the last one turns the page from orange to the screen's own
/// background and the dots from the lock into a 2, for a 2-day streak.
/// Back from the streak returns to the lock; "Set up Shipped" goes on to
/// connecting GitHub.
struct PracticeDayTwoStep: View {
    let practice: PracticeModel

    @Environment(\.onboarding) private var onboarding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ripple: DotRipple?
    /// Goes up each time the last commit ships, for the haptic; going back
    /// to the lock plays none.
    @State private var streaks = 0

    /// Day two opens one commit short of the goal.
    private static let opening = PracticeDay(commits: PracticeDay.goal - 1)

    init(practice: PracticeModel = .shared) {
        self.practice = practice
    }

    var body: some View {
        let shipped = practice.dayTwoShipped
        // One page for both, so the dots fly from the lock into the 2.
        PracticePage(
            isPractice: true,
            headline: shipped ? Text(Self.wellDone) : dayTwo,
            shape: shipped ? .number(PracticeDay.streak) : .lock(fill: Self.opening.fill),
            tint: shipped ? Color.brandText : nil,
            ripple: ripple,
            dotsLabel: shipped ? Text(PracticeStreak.streak) : nil,
            dotsIdentifier: shipped ? "practice.streak" : nil
        ) {
            if shipped {
                PracticeStreak()
            } else {
                PracticeCount(commits: Self.opening.commits, line: Self.opening.hint.text)
            }
        } action: {
            if shipped {
                PracticeButton(
                    title: Text("Set up Shipped", tableName: "Practice",
                                comment: "Practice day two: the button that ends the practice and starts the real setup."),
                    identifier: "onboarding.continue",
                    style: .shippedBrand
                ) { onboarding.finish() }
            } else {
                PracticeButton(
                    title: Text("Ship the last commit", tableName: "Practice",
                                comment: "Practice day two: the button that ships the last pretend commit."),
                    identifier: "practice.ship",
                    action: shipLast
                )
            }
        }
        .onboardingSurface(shipped ? .canvas : .brand)
        .onboardingBack(isActive: shipped) {
            withShippedAnimation(Motion.rise, reduceMotion: reduceMotion) { practice.dayTwoShipped = false }
        }
        .haptic(.goalMet, trigger: streaks)
        // The button that shipped it gives way to "Set up Shipped".
        .announces(shipped ? Self.streakWords : [], trigger: shipped)
    }

    private var dayTwo: Text {
        Text("Day \(PracticeDay.streak)\nApps locked.", tableName: "Practice",
             comment: "Practice day two (onboarding step 4): the headline, as 'Day 2' then 'Apps locked.'")
    }

    /// The page's words once the last commit shipped, top to bottom.
    static var streakWords: [String] { [wellDone, PracticeStreak.streak, PracticeStreak.eachDay] }

    private static var wellDone: String {
        String(localized: "Well done", table: "Practice",
               comment: "Practice day two, once the last commit shipped: the headline.")
    }

    private func shipLast() {
        guard !practice.dayTwoShipped else { return }
        ripple = .commit()
        streaks += 1
        withShippedAnimation(Motion.rise, reduceMotion: reduceMotion) { practice.dayTwoShipped = true }
    }
}

/// "2-day streak" and the line under it. VoiceOver reads "2-day streak" on
/// the dots' big 2, so here it reads only the line.
private struct PracticeStreak: View {
    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(Self.streak)
                .shippedFont(.title)
                .foregroundStyle(surface.primaryText)
            Text(Self.eachDay)
                .shippedFont(.lede)
                .foregroundStyle(surface.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.eachDay))
        .accessibilityIdentifier("practice.line")
    }

    static var streak: String {
        String(localized: "\(PracticeDay.streak)-day streak", table: "Practice",
               comment: "Practice day two, once the last commit shipped: the pretend streak, as '2-day streak'.")
    }

    static var eachDay: String {
        String(localized: "\(PracticeDay.goal) of \(PracticeDay.goal) commits each day.", table: "Practice",
               comment: "Practice day two, under the streak: both pretend days met the goal, as '3 of 3 commits each day.'")
    }
}

