// GoalRules.swift
// What steps 5 to 8 decide, kept apart from their views so it can be
// tested. The dial's numbers are the onboarding prototype's.
import CoreGraphics
import Foundation
import SharedKit

/// Step 6's goal: where it starts, and how the last 28 days did against it.
enum GoalStepRules {
    /// The goal the dial starts on, from the approved prototype.
    static let start = 5

    /// The goal shown on arrival: the user's own if they set one, as when
    /// they come back to the step, else `start`.
    static func initialGoal(_ setting: Stamped<Int>) -> Int {
        setting.changedAt == .distantPast ? start : setting.value
    }

    /// How many of `days` had at least `goal` commits.
    static func daysMet(goal: Int, in days: [Int]) -> Int {
        days.filter { $0 >= goal }.count
    }
}

/// The words under a large number, which is drawn apart from them. A string
/// catalog's plural must hold its number, so each has a string for 1 and one
/// for the rest.
enum GoalWords {
    static func unit(_ goal: Int) -> String {
        goal == 1
            ? String(localized: "commit a day", table: "OnboardingGoal",
                     comment: "Daily goal step: the words under the large number when the goal is 1, as '1 commit a day'.")
            : String(localized: "commits a day", table: "OnboardingGoal",
                     comment: "Daily goal step: the words under the large number when the goal is 2 or more, as '5 commits a day'.")
    }

    /// The same, ending the promise's sentence.
    static func promiseUnit(_ goal: Int) -> String {
        goal == 1
            ? String(localized: "commit a day.", table: "OnboardingGoal",
                     comment: "Promise step: the words under the large number when the goal is 1, ending the sentence 'I promise to ship 1 commit a day.'")
            : String(localized: "commits a day.", table: "OnboardingGoal",
                     comment: "Promise step: the words under the large number when the goal is 2 or more, ending the sentence 'I promise to ship 5 commits a day.'")
    }
}

/// How hard a goal is, in the prototype's four words.
enum GoalLevel: Int, CaseIterable {
    case casual, regular, serious, intense

    init(goal: Int) {
        switch goal {
        case ...2: self = .casual
        case 3...4: self = .regular
        case 5...6: self = .serious
        default: self = .intense
        }
    }
}

/// The size steps 6 and 7 draw their large numbers and drawings at.
enum GoalPageScale {
    /// The prototype's page between its header and its button.
    private static let referenceHeight: CGFloat = 620

    /// Points per reference point for a page of `size`: 1 on the
    /// prototype's phone, less where the page is narrower or short.
    static func scale(for size: CGSize) -> CGFloat {
        let byWidth = size.width / DotLayouts.referenceWidth
        let byHeight = size.height / referenceHeight
        return min(byWidth, max(0.6, min(byHeight, 1)))
    }
}

/// The goal dial: numbers in a row under a lens that makes the middle one
/// large. A position is a goal, with fractions while it moves.
enum GoalDialMath {
    static let range = CommitGoal.range
    /// How far a finger moves the dial by one, in reference points.
    static let pointsPerCommit: CGFloat = 143
    /// How fast a throw slows down.
    private static let friction = 5.65
    /// The fastest throw, in commits a second.
    private static let topSpeed = 32.0

    /// The goal at a position.
    static func goal(at position: Double) -> Int {
        Int(clamped(position).rounded())
    }

    static func clamped(_ position: Double) -> Double {
        min(max(position, Double(range.lowerBound)), Double(range.upperBound))
    }

    /// Where the dial is once a finger has moved `points` sideways from
    /// `start`. Past either end it gives a little and holds.
    static func position(from start: Double, movedBy points: CGFloat, scale: CGFloat) -> Double {
        let wanted = start - Double(points / (pointsPerCommit * scale))
        let edge = clamped(wanted)
        return edge + 0.32 * tanh((wanted - edge) * 2.15)
    }

    /// The goal a throw lands on, from where the finger let go and how
    /// fast it was moving sideways, in points a second.
    static func landing(from position: Double, velocity: CGFloat, scale: CGFloat) -> Int {
        let speed = -Double(velocity / (pointsPerCommit * scale))
        let held = min(max(speed, -topSpeed), topSpeed)
        return goal(at: position + held / friction)
    }

    /// Where a number's edge sits, in reference points from the middle, for
    /// a distance in commits. Neighbours share an edge, so they never
    /// touch.
    static func lens(_ distance: Double) -> Double {
        64 * distance + 97 * tanh(1.97 * distance)
    }

    /// Where a tap takes `goal`: to the neighbour under it, `x` points from
    /// the middle, or nowhere on the goal itself.
    static func goal(tappedAt x: CGFloat, from goal: Int, scale: CGFloat) -> Int {
        guard abs(x) > lens(0.5) * scale else { return goal }
        return self.goal(at: Double(x < 0 ? goal - 1 : goal + 1))
    }

    /// Eases from 0 to 1.
    static func ease(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// How the last 28 days are drawn: a bar a day, and the goal's line across
/// them. A bar reaches the line only on a day that would have met the goal.
struct GoalChartScale: Equatable {
    /// The most commits the chart has room for.
    let top: Int
    let height: CGFloat

    /// A quiet stretch still leaves the line room to move.
    static let smallestTop = 10
    /// A day with no commits, as a dot.
    static let emptyBar: CGFloat = 7

    init(days: [Int], height: CGFloat) {
        top = max(Self.smallestTop, days.max() ?? 0)
        self.height = height
    }

    /// A commit's height. The line above the tallest bar still fits.
    var stride: CGFloat { max(0, height - 2 * Self.emptyBar) / CGFloat(top + 1) }

    func barHeight(_ commits: Int) -> CGFloat {
        Self.emptyBar + CGFloat(commits) * stride
    }

    /// The line's height for a goal: half a commit under a bar that meets
    /// it. A goal past the chart's top stays just above every bar.
    func lineHeight(_ goal: Double) -> CGFloat {
        Self.emptyBar + (CGFloat(min(goal, Double(top + 1))) - 0.5) * stride
    }

    /// Where dragging the line up by `points` takes it from `start`. The
    /// line stops above the tallest bar, so a goal already past it only
    /// changes once the line comes down.
    func position(from start: Double, raisedBy points: CGFloat) -> Double {
        let highest = Double(top + 1)
        guard stride > 0, start <= highest || points < 0 else { return start }
        return GoalDialMath.clamped(min(min(start, highest) + Double(points / stride), highest))
    }
}

/// Step 8's days: a tap turns one on or off, but the last one stays on.
enum CountingDaysRules {
    static func toggled(_ day: Weekday, in counting: CountingDays) -> CountingDays {
        var days = counting.days
        if days.remove(day) == nil { days.insert(day) }
        return CountingDays(days) ?? counting
    }
}

/// A finger swiping across the week: it turns each day it reaches on or
/// off once, the one it started on included. Until it leaves that day it
/// changes nothing, so a tap stays a tap.
struct WeekSweep: Equatable {
    private var last: Int
    private var visited: Set<Int> = []

    init(from index: Int) { last = index }

    /// Whether the finger left the day it started on.
    var hasMoved: Bool { !visited.isEmpty }

    /// The days reached by moving to `index`, those a quick finger skipped
    /// included, in the order it passed them.
    mutating func move(to index: Int) -> [Int] {
        guard index != last else { return [] }
        let passed = index > last ? Array(last...index) : (index...last).reversed()
        last = index
        return passed.filter { visited.insert($0).inserted }
    }

    /// The day under `x` in a row `width` wide of 7 buttons, `size` each.
    static func index(at x: CGFloat, width: CGFloat, size: CGFloat) -> Int {
        let spacing = (width - size) / 6
        guard spacing > 0 else { return 0 }
        return min(max(Int(((x - size / 2) / spacing).rounded()), 0), 6)
    }
}
