// AnnouncementTests.swift
// What VoiceOver is told when a page changes in place (#579). VoiceOver
// doesn't run here, so an `Announcer` that keeps what it is given stands in.
import Observation
import SharedKit
import SwiftUI
import UIKit
import XCTest
@testable import Shipped

@MainActor
final class AnnouncementTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    // MARK: The announcer

    func testWordsAreSaidOnceEachTimeTheTriggerChanges() {
        let heard = Heard(), page = PageState()
        show(TriggeredPage(page: page), heard)
        XCTAssertEqual(heard.words, [], "Nothing changed yet")
        page.changes += 1
        settle()
        XCTAssertEqual(heard.words, ["First\nSecond"])
        page.unrelated += 1
        settle()
        XCTAssertEqual(heard.words, ["First\nSecond"])
        page.changes += 1
        settle()
        XCTAssertEqual(heard.words, ["First\nSecond", "First\nSecond"])
    }

    func testNothingIsSaidWhileVoiceOverIsOff() {
        let heard = Heard(isVoiceOverOn: false)
        heard.announcer.announce(["Words"])
        XCTAssertEqual(heard.words, [])
    }

    func testNoWordsSayNothing() {
        let heard = Heard()
        heard.announcer.announce([])
        XCTAssertEqual(heard.words, [])
    }

    // MARK: Today

    func testMeetingTheGoalOnTodaySaysTheCount() {
        let heard = Heard()
        let store = FakeStore(.threeOfFive)
        let model = AppModel(source: store)
        show(TodayScreen().environment(model).environment(Router()).environment(RemoteFlags.fixed([:]))
            .environment(\.scenePhase, .active), heard)

        addCommit(4, to: store, model)
        XCTAssertEqual(model.isGoalMet, false)
        XCTAssertEqual(heard.words, [], "One short of the goal")
        addCommit(5, to: store, model)
        XCTAssertEqual(model.isGoalMet, true)
        XCTAssertEqual(heard.words, ["5 of 5 commits"])
        addCommit(6, to: store, model)
        XCTAssertEqual(heard.words, ["5 of 5 commits"], "The goal is met once")
        XCTAssertEqual(heard.timings, [.now], "The recap opens at the same moment")
    }

    func testADayOffSaysNoCount() {
        var state = TodayState(TodayInput(day: nil, kind: nil, count: 5, isGoalMet: true, goal: 5,
                                          countingDays: .weekdays, streaks: nil))
        XCTAssertEqual(TodayScreen.goalMetWords(state), ["5 of 5 commits"])
        state.phase = .dayOff(back: nil)
        XCTAssertEqual(TodayScreen.goalMetWords(state), [])
    }

    // MARK: Recap

    func testTheRecapSaysWellDoneOnlyOnceItHasPlayed() {
        let content = RecapContent(day: nil, lines: [], total: 5, appsOpenUntil: nil, pages: [])
        XCTAssertEqual(RecapWords.words(for: .recap, content: content, recapFinished: false), [])
        XCTAssertEqual(RecapWords.words(for: .recap, content: content, recapFinished: true),
                       ["Well done.", "5 commits today."])

        let until = Date(timeIntervalSinceReferenceDate: 0)
        let open = RecapContent(day: nil, lines: [], total: 1, appsOpenUntil: until, pages: [])
        XCTAssertEqual(RecapWords.words(for: .recap, content: open, recapFinished: true),
                       ["Well done.", "1 commit today.",
                        "Your apps are open until \(until.formatted(.dateTime.hour().minute()))."])
    }

    func testEachPageAfterTheGoalSaysItsTitleAndBigLine() {
        XCTAssertEqual(words(.streak(StreakPage(length: 13, week: []))), ["Goal met", "13 days in a row"])
        XCTAssertEqual(words(.finish(FinishPage(today: .now, usual: .now, weekday: .now, earlierBy: .seconds(3 * 3600),
                                                todayShare: 0.5, usualShare: 0.6))),
                       ["Faster than usual", "3 hours early"])
        XCTAssertEqual(words(.week(WeekPage(total: 37, days: [], best: .none))), ["This week so far", "37 commits"])
        XCTAssertEqual(words(.milestone(MilestonePage(current: 13, milestone: 30))),
                       ["Next stop", "17 days to 30 in a row."])
    }

    // MARK: Onboarding

    func testThePracticesStreakIsSaidOnce() {
        let heard = Heard(), practice = PracticeModel()
        show(PracticeDayTwoStep(practice: practice), heard)
        XCTAssertEqual(heard.words, [])
        practice.dayTwoShipped = true
        settle()
        XCTAssertEqual(heard.words, ["Well done\n2-day streak\n3 of 3 commits each day."])
        practice.dayTwoShipped = false
        settle()
        XCTAssertEqual(heard.words.count, 1, "Back to the lock says nothing")
    }

    // MARK: Settings and Notifications

    func testSavingLocksAgainWaitsForTheChangeToBeRead() {
        let heard = Heard(), page = PageState()
        show(LocksAgainPage(page: page).environment(Router()), heard)
        page.isOn = true
        settle()
        XCTAssertEqual(heard.words, ["Saving locks your apps again."])
        XCTAssertEqual(heard.timings, [.afterSpeech])
        page.isOn = false
        settle()
        XCTAssertEqual(heard.words.count, 1, "The line going away says nothing")
    }

    func testFailedSavesSayTheirLine() {
        XCTAssertEqual(SettingsDoneButton.saveFailedWords, "Couldn’t save. Try again.")
        XCTAssertEqual(NotificationSettingsScreen.saveFailedWords, "Couldn’t save. Try again.")
    }

    // MARK: Second device

    func testEachFailedSaveOnTheSecondDeviceIsSaid() throws {
        let heard = Heard(), source = FailingStore(FakeStore(.secondDevice))
        let app = AppModel(source: source, iCloud: .fixed(.on))
        let flow = try secondDeviceFlow(app)
        show(SecondDeviceFlowContent(flow: flow).environment(app).environment(Router()), heard)

        flow.startFresh()
        settle()
        XCTAssertEqual(flow.page, .welcome)
        XCTAssertEqual(heard.words, ["Couldn’t save. Try again."])
        flow.startFresh()
        settle()
        XCTAssertEqual(heard.words, Array(repeating: "Couldn’t save. Try again.", count: 2))
    }

    /// With both steps done already, Welcome back's button fails to finish
    /// and moves on to finish setup, which shows the line.
    func testASaveThatFailsAsThePageChangesIsStillSaid() throws {
        let heard = Heard(), store = FakeStore(.secondDevice)
        var device = store.snapshot.device ?? DeviceSetup(deviceID: UUID())
        device.screenTimeAllowed = true
        device.appSelection = Data("fixture picks".utf8)
        try store.save(.device(device))
        let app = AppModel(source: FailingStore(store), iCloud: .fixed(.on))
        let flow = try secondDeviceFlow(app)
        show(SecondDeviceFlowContent(flow: flow).environment(app).environment(Router()), heard)

        flow.goOn()
        settle()
        XCTAssertEqual(flow.page, .finishSetup)
        XCTAssertEqual(heard.words, ["Couldn’t save. Try again."])
    }

    // MARK: Emergency pass

    func testAPassThatCouldntStartSaysSoOnlyWhileItIsAvailable() throws {
        XCTAssertEqual(EmergencyPassScreen.failureWords(.available), ["Couldn’t start your pass. Try again."])
        XCTAssertEqual(EmergencyPassScreen.failureWords(nil), ["Couldn’t start your pass. Try again."])
        let used = try XCTUnwrap(AppModel(source: FakeStore(.passUsed)).pass)
        XCTAssertEqual(EmergencyPassScreen.failureWords(used), [], "The page shows when it was used instead")
    }

    // MARK: Helpers

    private func words(_ page: AfterPage) -> [String] {
        RecapWords.words(for: .after(page), content: .unavailable(total: 0), recapFinished: true)
    }

    private func show(_ page: some View, _ heard: Heard) {
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: frame)
        window.frame = frame
        window.rootViewController = UIHostingController(rootView: page.environment(\.announcer, heard.announcer))
        window.isHidden = false
        window.layoutIfNeeded()
        self.window = window
        settle()
    }

    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    /// Makes today's count `number`, one commit at a time, as pushes do.
    private func addCommit(_ number: Int, to store: FakeStore, _ model: AppModel) {
        guard let day = model.todayInterval?.day,
              let index = store.snapshot.days.lastIndex(where: { $0.day == day }),
              let id = CommitID(rawValue: String(format: "deb0%08lx", number)),
              let account = store.snapshot.activeAccounts.first?.id else {
            return XCTFail("The fixture has no commits today")
        }
        var snapshot = store.snapshot
        snapshot.days[index].commits.append(CommitRecord(
            id: id, repo: "mona/hello-world", branch: "main", defaultBranch: "main",
            accounts: [account], receivedAt: store.now, landedAt: store.now, messageLine: nil
        ))
        store.replace(snapshot)
        model.reload()
        XCTAssertEqual(model.todayCount, number)
        settle()
    }

    private func secondDeviceFlow(_ app: AppModel) throws -> SecondDeviceFlowModel {
        let suite = "AnnouncementTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return SecondDeviceFlowModel(app: app, store: SecondDeviceProgressStore(defaults: defaults),
                                     onboardingStore: OnboardingProgressStore(defaults: defaults))
    }
}

/// Keeps what would be said.
@MainActor
private final class Heard {
    private(set) var words: [String] = []
    private(set) var timings: [AnnouncementTiming] = []
    private let isVoiceOverOn: Bool

    init(isVoiceOverOn: Bool = true) { self.isVoiceOverOn = isVoiceOverOn }

    var announcer: Announcer {
        Announcer(isVoiceOverOn: { self.isVoiceOverOn }, post: { words, timing in
            self.words.append(words)
            self.timings.append(timing)
        })
    }
}

/// What a test changes on the page it shows.
@MainActor
@Observable
private final class PageState {
    var changes = 0
    var unrelated = 0
    var isOn = false
}

private struct TriggeredPage: View {
    let page: PageState

    var body: some View {
        Text(verbatim: "\(page.changes) \(page.unrelated)")
            .announces(["First", "Second"], trigger: page.changes)
    }
}

private struct LocksAgainPage: View {
    let page: PageState

    var body: some View {
        SettingsDoneButton(locksAgain: page.isOn) {}
    }
}

/// Reads as its fake does; every save fails.
@MainActor
private final class FailingStore: AppDataSource {
    struct Failed: Error {}
    private let store: FakeStore

    init(_ store: FakeStore) { self.store = store }

    var now: Date { store.now }
    var timeZone: TimeZone { store.timeZone }
    func load() throws -> AppSnapshot { try store.load() }
    func save(_ change: StoreChange) throws { throw Failed() }
    func changes() -> AsyncStream<Void> { store.changes() }
    func refresh() async {}
}
