// GoalStepTests.swift
import SwiftUI
import XCTest
import SharedKit
@testable import Shipped

/// What onboarding steps 5 to 8 decide, draw and save (#110).
final class GoalStepTests: XCTestCase {
    // MARK: The goal

    func testTheGoalStartsAtFiveUntilTheUserSetsOne() {
        XCTAssertEqual(GoalStepRules.initialGoal(.initial(CommitGoal.initial)), 5)
        let own = Stamped(1, changedAt: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(GoalStepRules.initialGoal(own), 1)
    }

    func testDaysMetCountsTheDaysAtOrOverTheGoal() {
        let days = [0, 4, 5, 6, 12]
        XCTAssertEqual(GoalStepRules.daysMet(goal: 5, in: days), 3)
        XCTAssertEqual(GoalStepRules.daysMet(goal: 1, in: days), 4)
        XCTAssertEqual(GoalStepRules.daysMet(goal: 100, in: days), 0)
    }

    func testLevels() {
        let levels = [1, 2, 3, 4, 5, 6, 7, 100].map(GoalLevel.init(goal:))
        XCTAssertEqual(levels, [.casual, .casual, .regular, .regular, .serious, .serious, .intense, .intense])
    }

    // MARK: The dial

    func testDraggingTheDialLeftRaisesTheGoal() {
        XCTAssertEqual(GoalDialMath.position(from: 5, movedBy: -143, scale: 1), 6, accuracy: 1e-9)
        XCTAssertEqual(GoalDialMath.position(from: 5, movedBy: 143, scale: 1), 4, accuracy: 1e-9)
        XCTAssertEqual(GoalDialMath.position(from: 5, movedBy: -143, scale: 2), 5.5, accuracy: 1e-9)
    }

    func testTheDialHoldsJustPastEitherEnd() {
        let low = GoalDialMath.position(from: 1, movedBy: 5000, scale: 1)
        XCTAssertLessThan(low, 1)
        XCTAssertGreaterThan(low, 0.5)
        XCTAssertEqual(GoalDialMath.goal(at: low), 1)
        let high = GoalDialMath.position(from: 100, movedBy: -5000, scale: 1)
        XCTAssertGreaterThan(high, 100)
        XCTAssertEqual(GoalDialMath.goal(at: high), 100)
    }

    func testAThrowLandsFurtherButNeverPastTheEnds() {
        XCTAssertEqual(GoalDialMath.landing(from: 5.2, velocity: 0, scale: 1), 5)
        XCTAssertEqual(GoalDialMath.landing(from: 5, velocity: -1430, scale: 1), 7)
        XCTAssertEqual(GoalDialMath.landing(from: 5, velocity: 100_000, scale: 1), 1)
        XCTAssertEqual(GoalDialMath.landing(from: 99, velocity: -100_000, scale: 1), 100)
    }

    func testATapGoesToTheNeighbourItIsOn() {
        XCTAssertEqual(GoalDialMath.goal(tappedAt: 0, from: 5, scale: 1), 5)
        XCTAssertEqual(GoalDialMath.goal(tappedAt: 100, from: 5, scale: 1), 5)
        XCTAssertEqual(GoalDialMath.goal(tappedAt: 110, from: 5, scale: 1), 6)
        XCTAssertEqual(GoalDialMath.goal(tappedAt: -110, from: 5, scale: 1), 4)
        XCTAssertEqual(GoalDialMath.goal(tappedAt: -110, from: 1, scale: 1), 1)
        XCTAssertEqual(GoalDialMath.goal(tappedAt: 110, from: 100, scale: 1), 100)
    }

    /// Every goal has an outline, so none draws as an empty space.
    func testEveryGoalHasAnOutline() {
        for goal in [1, 5, 9, 10, 57, 100] {
            let outline = NumberOutline(goal, locale: Locale(identifier: "en_US"))
            XCTAssertGreaterThan(outline.width, 0, "\(goal)")
            XCTAssertGreaterThan(outline.height, 0, "\(goal)")
            XCTAssertEqual(outline.path.boundingRect.midX, 0, accuracy: 0.5, "\(goal)")
            XCTAssertEqual(outline.path.boundingRect.midY, 0, accuracy: 0.5, "\(goal)")
        }
        let box = CGRect(x: 0, y: 0, width: 300, height: 160)
        let drawn = GoalNumber(goal: 100, locale: Locale(identifier: "en_US")).path(in: box).boundingRect
        XCTAssertTrue(box.insetBy(dx: -1, dy: -5).contains(drawn), "\(drawn)")
    }

    // MARK: The last 28 days

    /// A bar passes the goal's line only on a day that met the goal.
    func testABarPassesTheLineOnlyWhenTheDayMeetsTheGoal() {
        for days in [[0, 3, 5, 9], [0, 40, 2, 17]] {
            let chart = GoalChartScale(days: days, height: 116)
            for goal in [1, 2, 5, 17, 40, 100] {
                for commits in days {
                    XCTAssertEqual(chart.barHeight(commits) > chart.lineHeight(Double(goal)), commits >= goal,
                                   "\(commits) commits, goal \(goal)")
                }
                XCTAssertLessThanOrEqual(chart.lineHeight(Double(goal)), chart.height)
            }
        }
    }

    func testDraggingTheLineUpRaisesTheGoal() {
        let chart = GoalChartScale(days: [3, 8], height: 124)
        XCTAssertEqual(chart.stride, 10, accuracy: 1e-9)
        XCTAssertEqual(chart.position(from: 5, raisedBy: 20), 7, accuracy: 1e-9)
        XCTAssertEqual(chart.position(from: 5, raisedBy: -500), 1, accuracy: 1e-9)
        XCTAssertEqual(chart.position(from: 5, raisedBy: 500), 11, accuracy: 1e-9)
        // Past the chart's top, only bringing the line down changes it.
        XCTAssertEqual(chart.position(from: 57, raisedBy: 0), 57, accuracy: 1e-9)
        XCTAssertEqual(chart.position(from: 57, raisedBy: 30), 57, accuracy: 1e-9)
        XCTAssertEqual(chart.position(from: 57, raisedBy: -20), 9, accuracy: 1e-9)
    }

    @MainActor
    func testHistoryIsReadOnceAndAgainForANewAccount() async {
        var reads = 0
        let history = GoalHistory { reads += 1; return [reads, 0] }
        history.read()
        history.read()
        XCTAssertTrue(history.isReading)
        await settle(history)
        XCTAssertEqual(history.days, [1, 0])
        history.read()
        XCTAssertFalse(history.isReading, "Already here")
        history.read(again: true)
        XCTAssertNil(history.days)
        await settle(history)
        XCTAssertEqual(history.days, [2, 0])
    }

    /// Either way there is nothing to show, but only silence is asked again.
    @MainActor
    func testNoCommitsOrNoAnswerIsNoHistory() async {
        for answer in [nil, [], [0, 0, 0]] as [[Int]?] {
            let history = GoalHistory { answer }
            history.read()
            await settle(history)
            XCTAssertNil(history.days)
            history.read()
            XCTAssertEqual(history.isReading, answer == nil)
        }
    }

    @MainActor
    private func settle(_ history: GoalHistory) async {
        for _ in 0..<1000 where history.isReading { await Task.yield() }
        XCTAssertFalse(history.isReading)
    }

    // MARK: The signature

    func testATapIsNotASignature() {
        let pad = CGSize(width: 300, height: 170)
        let start = Date(timeIntervalSince1970: 0)
        var signature = Signature()
        XCTAssertTrue(signature.isEmpty)
        signature.begin(at: CGPoint(x: 10, y: 10), time: start, in: pad)
        XCTAssertFalse(signature.isEmpty)
        XCTAssertFalse(signature.isSigned)
        signature.add(CGPoint(x: 10.2, y: 10), time: start, in: pad)
        XCTAssertFalse(signature.isSigned, "Too small to see")
        signature.add(CGPoint(x: 60, y: 400), time: start.addingTimeInterval(0.02), in: pad)
        XCTAssertTrue(signature.isSigned)
        XCTAssertEqual(signature.strokes[0].last?.y, 170, "Kept inside the pad")
        signature.clear()
        XCTAssertEqual(signature, Signature())
    }

    func testTheDrawnSignatureFitsThePad() {
        for pad in [CGSize(width: 280, height: 110), CGSize(width: 390, height: 202)] {
            let signature = Signature.drawn(in: pad)
            XCTAssertTrue(signature.isSigned)
            for point in signature.strokes.joined() {
                XCTAssertTrue(CGRect(origin: .zero, size: pad).contains(CGPoint(x: point.x, y: point.y)), "\(point)")
            }
        }
    }

    // MARK: The days that count

    func testTheLastDayStaysOn() throws {
        func toggled(_ day: Weekday, in days: Set<Weekday>) throws -> Set<Weekday> {
            CountingDaysRules.toggled(day, in: try XCTUnwrap(CountingDays(days))).days
        }
        XCTAssertEqual(try toggled(.monday, in: [.monday, .friday]), [.friday])
        XCTAssertEqual(try toggled(.friday, in: [.friday]), [.friday])
        XCTAssertEqual(try toggled(.sunday, in: [.friday]), [.friday, .sunday])
    }

    func testASweepTurnsEachDayItReachesOnce() {
        var sweep = WeekSweep(from: 2)
        XCTAssertEqual(sweep.move(to: 2), [], "Still a tap")
        XCTAssertFalse(sweep.hasMoved)
        XCTAssertEqual(sweep.move(to: 5), [2, 3, 4, 5], "Skipped days included")
        XCTAssertTrue(sweep.hasMoved)
        XCTAssertEqual(sweep.move(to: 3), [], "Back over the same days")
        XCTAssertEqual(sweep.move(to: 0), [1, 0])
    }

    func testTheDayUnderAFinger() {
        // Seven buttons of 44, their middles 50 apart.
        XCTAssertEqual(WeekSweep.index(at: 22, width: 344, size: 44), 0)
        XCTAssertEqual(WeekSweep.index(at: 122, width: 344, size: 44), 2)
        XCTAssertEqual(WeekSweep.index(at: 340, width: 344, size: 44), 6)
        XCTAssertEqual(WeekSweep.index(at: -80, width: 344, size: 44), 0)
        XCTAssertEqual(WeekSweep.index(at: 900, width: 344, size: 44), 6)
    }

    // MARK: Words and the mark

    /// The words under the large number leave the number out, and still
    /// follow it.
    func testTheWordsUnderTheNumberFollowIt() {
        func words(_ key: String.LocalizationValue) -> String {
            String(localized: key, table: "OnboardingGoal", locale: Locale(identifier: "en"))
        }
        XCTAssertEqual(words("goal unit \(1)"), "commit a day")
        XCTAssertEqual(words("goal unit \(5)"), "commits a day")
        XCTAssertEqual(words("promise unit \(1)"), "commit a day.")
        XCTAssertEqual(words("promise unit \(100)"), "commits a day.")
    }

    func testTheGitHubMarkDraws() throws {
        XCTAssertFalse(try DotPath.polygons(GitHubMark.pathData).isEmpty)
        let bounds = GitHubMark().path(in: CGRect(x: 0, y: 0, width: 24, height: 24)).boundingRect
        XCTAssertEqual(bounds.midX, 12, accuracy: 0.5)
        XCTAssertEqual(bounds.width, 23, accuracy: 1)
    }
}
