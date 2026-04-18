// GoalEvaluator.swift
import Foundation

/// Pure goal evaluator. Single source of truth for "is today unlocked?".
public enum GoalEvaluator {
    /// Returns `true` if the user's progress satisfies their goal under the
    /// configured combiner. Disabled (nil) metrics are skipped entirely.
    /// If *every* metric is disabled, the goal is trivially met — the caller
    /// is responsible for refusing to shield with an empty goal if that's not
    /// desired UX.
    public static func isMet(goal: Goal, progress: DailyProgress) -> Bool {
        let checks = activeChecks(goal: goal, progress: progress)
        guard !checks.isEmpty else { return true }
        switch goal.combiner {
        case .all:
            return checks.allSatisfy { $0 }
        case .any:
            return checks.contains(true)
        }
    }

    private static func activeChecks(goal: Goal, progress: DailyProgress) -> [Bool] {
        var results: [Bool] = []
        if let target = goal.commits {
            results.append(progress.commits >= target)
        }
        if let target = goal.prsClosed {
            results.append(progress.prsClosed >= target)
        }
        if let target = goal.issuesClosed {
            results.append(progress.issuesClosed >= target)
        }
        return results
    }
}
