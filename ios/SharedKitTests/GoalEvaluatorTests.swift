// GoalEvaluatorTests.swift
import XCTest
@testable import SharedKit

final class GoalEvaluatorTests: XCTestCase {
    func testAllMetricsNilReturnsTrue() {
        let goal = Goal(combiner: .all)
        let progress = DailyProgress.zero
        XCTAssertTrue(GoalEvaluator.isMet(goal: goal, progress: progress))
    }

    func testSingleMetricMet() {
        let goal = Goal(commits: 3, combiner: .all)
        let progress = DailyProgress(commits: 3)
        XCTAssertTrue(GoalEvaluator.isMet(goal: goal, progress: progress))
    }

    func testAllCombinerPartialMissFails() {
        let goal = Goal(commits: 3, prsClosed: 1, combiner: .all)
        let progress = DailyProgress(commits: 3, prsClosed: 0)
        XCTAssertFalse(GoalEvaluator.isMet(goal: goal, progress: progress))
    }

    func testAnyCombinerSingleHit() {
        let goal = Goal(commits: 3, prsClosed: 1, combiner: .any)
        let progress = DailyProgress(commits: 0, prsClosed: 1)
        XCTAssertTrue(GoalEvaluator.isMet(goal: goal, progress: progress))
    }

    func testThresholdMetExactly() {
        let goal = Goal(commits: 5, combiner: .all)
        let progress = DailyProgress(commits: 5)
        XCTAssertTrue(GoalEvaluator.isMet(goal: goal, progress: progress))
    }

    func testProgressGreaterThanTargetStillMet() {
        let goal = Goal(commits: 2, combiner: .all)
        let progress = DailyProgress(commits: 99)
        XCTAssertTrue(GoalEvaluator.isMet(goal: goal, progress: progress))
    }

    func testDisabledMetricDoesNotBlockCombinerAll() {
        let goal = Goal(commits: 1, prsClosed: nil, issuesClosed: nil, combiner: .all)
        let progress = DailyProgress(commits: 1)
        XCTAssertTrue(GoalEvaluator.isMet(goal: goal, progress: progress))
    }

    func testAnyCombinerAllMissFails() {
        let goal = Goal(commits: 2, prsClosed: 2, combiner: .any)
        let progress = DailyProgress(commits: 1, prsClosed: 1)
        XCTAssertFalse(GoalEvaluator.isMet(goal: goal, progress: progress))
    }
}
