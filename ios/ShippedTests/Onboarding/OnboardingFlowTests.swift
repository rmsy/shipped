// OnboardingFlowTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// A fixture's data, in the current time zone.
private func snapshot(_ fixture: Fixture) -> AppSnapshot {
    fixture.snapshot(now: Fixture.now(in: .current), timeZone: .current)
}

/// A new install with GitHub linked and Screen Time allowed already.
private func satisfied() -> AppSnapshot {
    var data = snapshot(.notSetUp)
    data.settings.accounts = snapshot(.threeOfFive).settings.accounts
    data.device?.screenTimeAllowed = true
    return data
}

/// Defaults of their own, empty, for one test.
private func freshDefaults(_ name: String = #function) -> UserDefaults {
    let suite = "OnboardingFlowTests.\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite) ?? .standard
}

@MainActor
final class OnboardingNavigationTests: XCTestCase {
    func testTheThirteenStepsRunInTheTicketsOrder() {
        XCTAssertEqual(OnboardingStep.allCases, [
            .distractions, .practiceLocked, .practiceUnlocked, .practiceDayTwo,
            .connectGitHub, .dailyGoal, .promise, .countingDays,
            .screenTime, .chooseApps, .notifications, .paywall, .goShip,
        ])
        XCTAssertEqual(OnboardingStep.count, 13)
        XCTAssertEqual(OnboardingStep.distractions.number, 1)
        XCTAssertEqual(OnboardingStep.connectGitHub.number, 5)
        XCTAssertEqual(OnboardingStep.goShip.number, 13)
    }

    func testANewInstallStartsAtTheFirstStep() {
        XCTAssertEqual(OnboardingNavigation.resume(completed: [], snapshot: snapshot(.notSetUp)), .distractions)
    }

    func testResumingReturnsToTheFirstUnfinishedStep() {
        let data = snapshot(.notSetUp)
        let firstFour: Set<OnboardingStep> = [.distractions, .practiceLocked, .practiceUnlocked, .practiceDayTwo]
        XCTAssertEqual(OnboardingNavigation.resume(completed: firstFour, snapshot: data), .connectGitHub)
        // A step left unfinished after going back is where it resumes.
        var gap = Set(OnboardingStep.allCases.prefix(11))
        gap.remove(.dailyGoal)
        XCTAssertEqual(OnboardingNavigation.resume(completed: gap, snapshot: data), .dailyGoal)
        let throughPaywall = Set(OnboardingStep.allCases.prefix(12))
        XCTAssertEqual(OnboardingNavigation.resume(completed: throughPaywall, snapshot: data), .goShip)
        XCTAssertEqual(OnboardingNavigation.resume(completed: Set(OnboardingStep.allCases), snapshot: data), .goShip)
    }

    func testStepsWhoseResultExistsAreNotAskedAgain() {
        let data = satisfied()
        XCTAssertTrue(OnboardingStep.connectGitHub.isSatisfied(by: data))
        XCTAssertTrue(OnboardingStep.screenTime.isSatisfied(by: data))
        XCTAssertFalse(OnboardingStep.paywall.isSatisfied(by: data))

        let firstFour: Set<OnboardingStep> = [.distractions, .practiceLocked, .practiceUnlocked, .practiceDayTwo]
        XCTAssertEqual(OnboardingNavigation.resume(completed: firstFour, snapshot: data), .dailyGoal)
        XCTAssertEqual(OnboardingNavigation.next(after: .practiceDayTwo, snapshot: data), .dailyGoal)
        XCTAssertEqual(OnboardingNavigation.next(after: .countingDays, snapshot: data), .chooseApps)
        XCTAssertEqual(OnboardingNavigation.previous(before: .dailyGoal, snapshot: data), .practiceDayTwo)
        XCTAssertEqual(OnboardingNavigation.previous(before: .chooseApps, snapshot: data), .countingDays)
    }

    func testARemovedAccountDoesNotCountAsConnected() {
        XCTAssertFalse(OnboardingStep.connectGitHub.isSatisfied(by: snapshot(.gitHubNotConnected)))
    }

    func testAnAccountTheAppIsInstalledNowhereForDoesNotCountAsConnected() {
        XCTAssertFalse(OnboardingStep.connectGitHub.isSatisfied(by: snapshot(.appNotInstalled)))
    }

    func testForwardAndBackWalkEveryStep() {
        let data = snapshot(.notSetUp)
        var step = OnboardingStep.distractions
        var walked = [step]
        while let next = OnboardingNavigation.next(after: step, snapshot: data) {
            step = next
            walked.append(step)
        }
        XCTAssertEqual(walked, OnboardingStep.allCases)
        // Go ship has no Back: walk back from the paywall.
        step = .paywall
        while let previous = OnboardingNavigation.previous(before: step, snapshot: data) {
            step = previous
            walked.append(step)
        }
        XCTAssertEqual(step, .distractions)
        XCTAssertEqual(walked.count, 24)
    }

    func testTheFirstStepAndGoShipHaveNoBack() {
        let data = snapshot(.notSetUp)
        XCTAssertNil(OnboardingNavigation.previous(before: .distractions, snapshot: data))
        XCTAssertNil(OnboardingNavigation.previous(before: .goShip, snapshot: data))
        for step in OnboardingStep.allCases.dropFirst().dropLast() {
            XCTAssertNotNil(OnboardingNavigation.previous(before: step, snapshot: data), "\(step)")
        }
        XCTAssertNil(OnboardingNavigation.next(after: .goShip, snapshot: data))
    }

    func testEachStepSitsOnThePrototypesBackground() {
        let brand: Set<OnboardingStep> = [.distractions, .practiceLocked, .practiceDayTwo, .connectGitHub, .paywall]
        for step in OnboardingStep.allCases {
            XCTAssertEqual(step.surface, brand.contains(step) ? .brand : .canvas, "\(step)")
        }
    }

    func testTheStatusBarIsDarkOnTheOrangeAndTheSystemsElsewhere() {
        XCTAssertEqual(OnboardingSurface.brand.statusBarScheme, .light)
        XCTAssertNil(OnboardingSurface.canvas.statusBarScheme)
    }
}

@MainActor
final class OnboardingProgressTests: XCTestCase {
    func testProgressRoundTripsAndClears() {
        let store = OnboardingProgressStore(defaults: freshDefaults())
        XCTAssertEqual(store.load(), OnboardingProgress())
        store.save(OnboardingProgress(completed: [.distractions, .connectGitHub]))
        XCTAssertEqual(store.load().completed, [.distractions, .connectGitHub])
        store.clear()
        XCTAssertEqual(store.load(), OnboardingProgress())
    }

    func testUnreadableProgressStartsOver() {
        let defaults = freshDefaults()
        defaults.set(Data("not json".utf8), forKey: OnboardingProgressStore.key)
        XCTAssertEqual(OnboardingProgressStore(defaults: defaults).load(), OnboardingProgress())
    }
}

@MainActor
final class OnboardingFlowModelTests: XCTestCase {
    /// Lets a move land: it waits one turn of the main actor.
    private func settle(_ flow: OnboardingFlowModel, until step: OnboardingStep) async {
        for _ in 0..<100 where flow.step != step { await Task.yield() }
    }

    func testFinishingSavesProgressAndMovesOn() async {
        let store = OnboardingProgressStore(defaults: freshDefaults())
        let flow = OnboardingFlowModel(app: AppModel(source: FakeStore(.notSetUp)), store: store)
        XCTAssertEqual(flow.step, .distractions)
        XCTAssertFalse(flow.canGoBack)

        flow.finish(flow.step)
        XCTAssertEqual(store.load().completed, [.distractions])
        await settle(flow, until: .practiceLocked)
        XCTAssertEqual(flow.step, .practiceLocked)
        XCTAssertEqual(flow.direction, .forward)
        XCTAssertTrue(flow.canGoBack)

        flow.back()
        await settle(flow, until: .distractions)
        XCTAssertEqual(flow.step, .distractions)
        XCTAssertEqual(flow.direction, .back)
        // Going back doesn't undo a finished step.
        XCTAssertEqual(store.load().completed, [.distractions])
    }

    func testAMoveInFlightIgnoresAnotherTap() async {
        let store = OnboardingProgressStore(defaults: freshDefaults())
        let flow = OnboardingFlowModel(app: AppModel(source: FakeStore(.notSetUp)), store: store)
        flow.finish(.distractions)
        flow.finish(.distractions)
        await settle(flow, until: .practiceLocked)
        // A late tap on the page on its way out doesn't finish the next step.
        flow.finish(.distractions)
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(flow.step, .practiceLocked)
        XCTAssertEqual(store.load().completed, [.distractions])
    }

    func testANewFlowResumesWhereTheLastOneStopped() {
        let store = OnboardingProgressStore(defaults: freshDefaults())
        store.save(OnboardingProgress(completed: Set(OnboardingStep.allCases.prefix(8))))
        let flow = OnboardingFlowModel(app: AppModel(source: FakeStore(.notSetUp)), store: store)
        XCTAssertEqual(flow.step, .screenTime)
    }

    func testSetupFinishesWithThePaywallAndNotBefore() async throws {
        let store = OnboardingProgressStore(defaults: freshDefaults())
        store.save(OnboardingProgress(completed: Set(OnboardingStep.allCases.prefix(10))))
        let data = FakeStore(.notSetUp)
        let app = AppModel(source: data)
        let flow = OnboardingFlowModel(app: app, store: store)
        XCTAssertEqual(flow.step, .notifications)

        flow.finish(flow.step)
        await settle(flow, until: .paywall)
        XCTAssertFalse(data.snapshot.setupFinished)

        flow.finish(flow.step)
        await settle(flow, until: .goShip)
        XCTAssertEqual(flow.step, .goShip)
        XCTAssertTrue(data.snapshot.setupFinished)
        // The flow stays on screen until a tab is picked.
        XCTAssertEqual(app.screen, .onboarding)

        flow.leave()
        XCTAssertEqual(app.screen, .tabs)
    }
}

@MainActor
final class OnboardingAnalyticsTests: XCTestCase {
    func testStepEventsNameOnlyTheStep() {
        XCTAssertEqual(AnalyticsEvent.onboardingStepShown(.connectGitHub).name, "onboarding_step_shown")
        XCTAssertEqual(AnalyticsEvent.onboardingStepCompleted(.paywall).name, "onboarding_step_completed")
        XCTAssertEqual(AnalyticsEvent.onboardingLeft(.screenTime).name, "onboarding_left")
        XCTAssertEqual(AnalyticsEvent.onboardingLeft(.screenTime).parameters,
                       ["step": .name("screenTime"), "step_number": .count(9)])
        XCTAssertEqual(AnalyticsEvent.activated.name, "activated")
        XCTAssertEqual(AnalyticsEvent.activated.parameters, [:])
    }

    func testActivationIsClaimedOncePerInstallAfterTheOnboardingPaywall() throws {
        let suite = "GoShipActivationTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = OnboardingProgressStore(defaults: defaults)

        // Go ship and the app model each hold their own value but share the flag.
        let goShip = GoShipActivation(defaults: defaults)
        let app = GoShipActivation(defaults: defaults)

        // No paywall finished on this device, as after the second-device flow.
        XCTAssertFalse(app.claim(4))
        progress.save(OnboardingProgress(completed: [.connectGitHub, .screenTime]))
        XCTAssertFalse(app.claim(4))

        progress.save(OnboardingProgress(completed: [.connectGitHub, .screenTime, .paywall]))
        XCTAssertFalse(app.claim(0))
        XCTAssertTrue(app.claim(1))
        XCTAssertFalse(goShip.claim(1))
        XCTAssertFalse(app.claim(2))
        XCTAssertTrue(defaults.bool(forKey: GoShipActivation.key))
    }

    func testTheAppModelSavesNothingOnFixtureData() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: GoShipActivation.key)
        defaults.removeObject(forKey: GoShipActivation.key)
        defer { defaults.set(saved, forKey: GoShipActivation.key) }

        let model = AppModel(source: FakeStore(.threeOfFive))
        XCTAssertEqual(model.todayCount, 3)
        XCTAssertFalse(defaults.bool(forKey: GoShipActivation.key))
    }
}

@MainActor
final class GoShipStateTests: XCTestCase {
    func testTheFlameLightsWithTheFirstCommit() {
        XCTAssertFalse(GoShipState(count: 0, goal: 5, isGoalMet: false, lockedApps: 3).isLit)
        XCTAssertTrue(GoShipState(count: 1, goal: 5, isGoalMet: false, lockedApps: 3).isLit)
    }

    func testOnlyPicksOfAppsAloneAreCounted() throws {
        XCTAssertNil(GoShipState.lockedApps(in: nil))
        XCTAssertNil(GoShipState.lockedApps(in: Data("not a selection".utf8)))
        // The fixtures' empty selection: nothing to count.
        XCTAssertNil(GoShipState.lockedApps(in: snapshot(.threeOfFive).device?.appSelection))
    }
}
