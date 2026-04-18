// ShieldControllerTests.swift
import XCTest
@testable import SharedKit

/// Tests the pure `ShieldController.syncDecision` matrix. The stateful
/// `ShieldController.sync(storage:)` can't be unit-tested on the simulator
/// without Family Controls entitlement authorization, but the decision
/// function is what actually encodes the shield behavior contract.
final class ShieldControllerTests: XCTestCase {
    private let progressBelow = DailyProgress(date: Date(), commits: 0)
    private let progressAtGoal = DailyProgress(date: Date(), commits: 3)
    private let commitGoal = Goal(commits: 3, combiner: .all)

    func testClearWhenGoalIsMet() {
        XCTAssertEqual(
            ShieldController.syncDecision(goal: commitGoal,
                                          progress: progressAtGoal,
                                          hasSelection: true),
            .clear
        )
    }

    func testClearWhenGoalIsMetEvenWithoutSelection() {
        XCTAssertEqual(
            ShieldController.syncDecision(goal: commitGoal,
                                          progress: progressAtGoal,
                                          hasSelection: false),
            .clear
        )
    }

    func testApplyWhenGoalNotMetAndSelectionExists() {
        XCTAssertEqual(
            ShieldController.syncDecision(goal: commitGoal,
                                          progress: progressBelow,
                                          hasSelection: true),
            .apply
        )
    }

    func testNoopWhenGoalNotMetAndNoSelection() {
        XCTAssertEqual(
            ShieldController.syncDecision(goal: commitGoal,
                                          progress: progressBelow,
                                          hasSelection: false),
            .noopNoSelection
        )
    }

    /// A goal with all metrics nil is vacuously "met" — apps should never be
    /// shielded in this configuration (user hasn't picked a goal yet).
    func testEmptyGoalIsVacuouslyMet() {
        let empty = Goal(combiner: .all)
        XCTAssertEqual(
            ShieldController.syncDecision(goal: empty,
                                          progress: progressBelow,
                                          hasSelection: true),
            .clear
        )
    }

    /// Reconciler-drops-below scenario: previously unlocked (progress above
    /// goal), recheck drops below, decision must flip to apply.
    func testTransitionFromUnlockToReshield() {
        // Before recheck: unlocked.
        XCTAssertEqual(
            ShieldController.syncDecision(goal: commitGoal,
                                          progress: progressAtGoal,
                                          hasSelection: true),
            .clear
        )
        // After recheck: below goal.
        XCTAssertEqual(
            ShieldController.syncDecision(goal: commitGoal,
                                          progress: progressBelow,
                                          hasSelection: true),
            .apply
        )
    }
}
