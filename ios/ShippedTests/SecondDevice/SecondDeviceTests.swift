// SecondDeviceTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The second-device flow's rules and its model, on the second device's
/// fixture (#106).
@MainActor
final class SecondDeviceTests: XCTestCase {
    private var suites: [String] = []

    override func tearDown() {
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
        suites = []
    }

    // MARK: Steps

    func testStepsAreScreenTimeThenApps() {
        var device = DeviceSetup(deviceID: UUID())
        XCTAssertEqual(SecondDeviceStep.next(on: device), .screenTime)
        device.screenTimeAllowed = true
        XCTAssertEqual(SecondDeviceStep.next(on: device), .chooseApps)
        device.appSelection = Data()
        XCTAssertNil(SecondDeviceStep.next(on: device))
    }

    func testScreenTimeAllowedAlreadyGoesStraightToApps() {
        let device = DeviceSetup(deviceID: UUID(), screenTimeAllowed: true)
        XCTAssertEqual(SecondDeviceStep.next(on: device), .chooseApps)
    }

    func testNoDeviceYetStartsWithScreenTime() {
        XCTAssertEqual(SecondDeviceStep.next(on: nil), .screenTime)
    }

    // MARK: Pages

    func testWelcomeFirstThenFinishSetup() {
        XCTAssertEqual(page(SecondDeviceProgress()), .welcome)
        XCTAssertEqual(page(SecondDeviceProgress(welcomed: true)), .finishSetup)
    }

    func testAStepShowsWhileItRuns() {
        XCTAssertEqual(page(SecondDeviceProgress(welcomed: true), step: .chooseApps), .step(.chooseApps))
    }

    func testAnotherICloudAccountIsAskedAboutFirstUntilAnswered() {
        XCTAssertEqual(page(SecondDeviceProgress(), iCloud: .differentAccount), .otherICloudAccount)
        XCTAssertEqual(page(SecondDeviceProgress(welcomed: true), iCloud: .differentAccount, step: .screenTime),
                       .otherICloudAccount)
        XCTAssertEqual(page(SecondDeviceProgress(), iCloud: .differentAccount, answered: true), .welcome)
    }

    func testOtherICloudStatusesAskNothing() {
        for status in CloudSyncStatus.allCases where status != .differentAccount {
            XCTAssertEqual(page(SecondDeviceProgress(), iCloud: status), .welcome, "\(status)")
        }
    }

    func testStartingFreshStaysInOnboarding() {
        let progress = SecondDeviceProgress(welcomed: true, startedFresh: true)
        XCTAssertEqual(page(progress, iCloud: .differentAccount, step: .screenTime), .startedFresh)
    }

    // MARK: Start fresh

    func testStartingFreshSkipsThePracticeAndGitHub() {
        XCTAssertEqual(StartingFresh.skippedSteps,
                       [.distractions, .practiceLocked, .practiceUnlocked, .practiceDayTwo, .connectGitHub])
    }

    func testStartingFreshResumesOnboardingAtTheGoal() {
        let model = AppModel(source: FakeStore(.secondDevice))
        let resumed = OnboardingNavigation.resume(completed: StartingFresh.skippedSteps, snapshot: model.snapshot)
        XCTAssertEqual(resumed, .dailyGoal)
    }

    func testStartFreshMarkerHidesDaysBeforeToday() throws {
        let today = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 17))
        let yesterday = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 16))
        let now = Date(timeIntervalSince1970: 1_797_500_000)
        var markers = SyncedMarkers()
        markers.lastReviewPromptAt = now
        let fresh = StartingFresh.markers(markers, today: today, now: now)
        XCTAssertEqual(fresh.startFresh.value, today)
        XCTAssertEqual(fresh.startFresh.changedAt, now)
        XCTAssertEqual(fresh.lastReviewPromptAt, now)
        XCTAssertTrue(StartFresh.hides(yesterday, markers: fresh))
        XCTAssertFalse(StartFresh.hides(today, markers: fresh))
    }

    // MARK: Waiting for iCloud

    func testWaitsOnlyUntilAnAnswerOrTheLimit() {
        XCTAssertTrue(ICloudWaitRule.waits(hasAnswered: false, timedOut: false, onboardingStarted: false))
        XCTAssertFalse(ICloudWaitRule.waits(hasAnswered: true, timedOut: false, onboardingStarted: false))
        XCTAssertFalse(ICloudWaitRule.waits(hasAnswered: false, timedOut: true, onboardingStarted: false))
    }

    func testNoWaitOnceOnboardingStarted() {
        XCTAssertFalse(ICloudWaitRule.waits(hasAnswered: false, timedOut: false, onboardingStarted: true))
    }

    func testTheLimitIsAFewSeconds() {
        XCTAssertGreaterThanOrEqual(ICloudWaitRule.limit, .seconds(3))
        XCTAssertLessThanOrEqual(ICloudWaitRule.limit, .seconds(10))
    }

    func testAFixedICloudHasAnswered() {
        XCTAssertTrue(AppModel.ICloudSync.fixed(.starting).hasAnswered())
    }

    // MARK: The flow

    func testSetupFinishesOnlyOnceBothStepsAreDone() throws {
        let (app, flow, store) = makeFlow()
        XCTAssertEqual(flow.page, .welcome)
        XCTAssertFalse(app.snapshot.setupFinished)

        flow.goOn()
        XCTAssertEqual(flow.page, .step(.screenTime))
        XCTAssertTrue(store.load().welcomed)

        try app.save(.device(changed(app) { $0.screenTimeAllowed = true }))
        flow.stepFinished(.screenTime)
        XCTAssertEqual(flow.page, .step(.chooseApps))
        XCTAssertFalse(app.snapshot.setupFinished)
        XCTAssertEqual(lockReason(app), .notSetUp)

        try app.save(.device(changed(app) { $0.appSelection = Data("fixture picks".utf8) }))
        // Both saved, the step not finished yet: still nothing locks.
        XCTAssertEqual(lockReason(app), .notSetUp)
        flow.stepFinished(.chooseApps)
        XCTAssertTrue(app.snapshot.setupFinished)
        XCTAssertEqual(app.screen, .tabs)
        XCTAssertNotEqual(lockReason(app), .notSetUp)
    }

    func testSetupNeverTurnsOnNotificationsHere() throws {
        let (app, flow, _) = makeFlow()
        flow.goOn()
        try app.save(.device(changed(app) { $0.screenTimeAllowed = true }))
        flow.stepFinished(.screenTime)
        try app.save(.device(changed(app) { $0.appSelection = Data("fixture picks".utf8) }))
        flow.stepFinished(.chooseApps)
        XCTAssertEqual(app.device?.notifyOnThisDevice, false)
    }

    func testALateFinishFromAnotherStepDoesNothing() {
        let (_, flow, _) = makeFlow()
        flow.goOn()
        flow.stepFinished(.chooseApps)
        XCTAssertEqual(flow.page, .step(.screenTime))
    }

    func testBackFromAStepShowsFinishSetup() {
        let (_, flow, _) = makeFlow()
        flow.goOn()
        flow.back()
        XCTAssertEqual(flow.page, .finishSetup)
    }

    func testReopeningAfterWelcomeShowsFinishSetup() {
        let (app, flow, store) = makeFlow()
        flow.goOn()
        let reopened = SecondDeviceFlowModel(app: app, store: store, onboardingStore: onboardingStore())
        XCTAssertEqual(reopened.page, .finishSetup)
    }

    func testStartFreshHidesHistoryKeepsAccountsAndRunsOnboardingFromTheGoal() {
        let onboarding = onboardingStore()
        let (app, flow, store) = makeFlow(onboardingStore: onboarding)
        let accounts = app.accounts
        flow.startFresh()

        XCTAssertEqual(app.syncedMarkers.startFresh.value, app.todayInterval?.day)
        XCTAssertEqual(app.accounts, accounts)
        XCTAssertFalse(app.accounts.isEmpty)
        XCTAssertTrue(onboarding.load().completed.isSuperset(of: StartingFresh.skippedSteps))
        XCTAssertTrue(store.load().startedFresh)
        XCTAssertEqual(flow.page, .startedFresh)
        XCTAssertFalse(app.snapshot.setupFinished)
        XCTAssertEqual(app.screen, .secondDevice)
    }

    func testMergingAnotherICloudAccountGoesOnToWelcome() async {
        let (app, flow, _) = makeFlow()
        app.iCloud = .fixed(.differentAccount)
        XCTAssertEqual(flow.page, .otherICloudAccount)
        await flow.mergeICloud()
        XCTAssertEqual(app.iCloudStatus, .on)
        XCTAssertEqual(flow.page, .welcome)
    }

    func testNotNowGoesOnWithoutMerging() {
        let (app, flow, _) = makeFlow()
        app.iCloud = .fixed(.differentAccount)
        flow.keepICloudApart()
        XCTAssertEqual(app.iCloudStatus, .differentAccount)
        XCTAssertEqual(flow.page, .welcome)
    }

    // MARK: Helpers

    private func page(_ progress: SecondDeviceProgress, iCloud: CloudSyncStatus = .on, answered: Bool = false,
                      step: SecondDeviceStep? = nil) -> SecondDevicePage {
        SecondDevicePage.current(progress: progress, iCloud: iCloud, answeredICloud: answered, step: step)
    }

    private func defaults() -> UserDefaults {
        let suite = "SecondDeviceTests.\(UUID().uuidString)"
        suites.append(suite)
        return UserDefaults(suiteName: suite) ?? .standard
    }

    private func onboardingStore() -> OnboardingProgressStore {
        OnboardingProgressStore(defaults: defaults())
    }

    private func makeFlow(onboardingStore onboarding: OnboardingProgressStore? = nil)
        -> (AppModel, SecondDeviceFlowModel, SecondDeviceProgressStore) {
        let app = AppModel(source: FakeStore(.secondDevice), iCloud: .fixed(.on))
        let store = SecondDeviceProgressStore(defaults: defaults())
        let flow = SecondDeviceFlowModel(app: app, store: store, onboardingStore: onboarding ?? onboardingStore())
        return (app, flow, store)
    }

    private func changed(_ app: AppModel, _ change: (inout DeviceSetup) -> Void) -> DeviceSetup {
        var device = app.device ?? DeviceSetup(deviceID: UUID())
        change(&device)
        return device
    }

    private func lockReason(_ app: AppModel) -> LockReason? {
        SettingsLockCheck.outcome(app.settings, snapshot: app.snapshot, now: app.now, timeZone: app.timeZone)?.reason
    }
}
