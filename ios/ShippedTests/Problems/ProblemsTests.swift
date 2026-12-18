// ProblemsTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The rules behind the problem screens and cards (#123), and the fixture
/// fixes their UI tests walk.
@MainActor
final class ProblemsTests: XCTestCase {
    private let account = LinkedAccount(id: 1001, login: "mona", linkedAt: .distantPast, changedAt: .distantPast)

    // MARK: Pages

    func testEachProblemHasItsPage() {
        XCTAssertEqual(ProblemPage(.reconnectGitHub, appMissing: false), .reconnectGitHub)
        XCTAssertEqual(ProblemPage(.gitHubNotConnected, appMissing: false), .connectGitHub)
        XCTAssertEqual(ProblemPage(.screenTimeOff, appMissing: false), .screenTimeOff)
    }

    func testReconnectingWithTheAppInstalledNowhereOffersConnect() {
        XCTAssertEqual(ProblemPage(.reconnectGitHub, appMissing: true), .connectGitHub)
        // Only reconnecting turns into connecting.
        XCTAssertEqual(ProblemPage(.screenTimeOff, appMissing: true), .screenTimeOff)
    }

    // MARK: Connect outcomes

    func testALinkedAccountFixesIt() {
        XCTAssertEqual(ConnectResult(.connected(account), reconnecting: true), .fixed)
        XCTAssertEqual(ConnectResult(.alreadyLinked(account), reconnecting: false), .fixed)
    }

    func testClosingGitHubsPageSaysNothing() {
        XCTAssertEqual(ConnectResult(.cancelled, reconnecting: true), .unchanged)
    }

    func testNoInstallationTurnsReconnectIntoConnect() {
        XCTAssertEqual(ConnectResult(.appNotInstalled, reconnecting: true), .appMissing)
        // Connecting already installs: there, no installation means no repos picked.
        XCTAssertEqual(ConnectResult(.appNotInstalled, reconnecting: false), .failed(.noRepos))
    }

    func testFailuresSayWhy() {
        let expected: [(GitHubConnect.Failure, ConnectFailure)] = [
            (.offline, .offline), (.gitHubRefused, .signIn), (.signInFailed, .signIn), (.otherAccount, .otherAccount),
            (.tryLater, .tryLater), (.server, .other), (.notSaved, .other), (.notLinked, .other),
        ]
        for (failure, reason) in expected {
            XCTAssertEqual(ConnectResult(.failed(failure), reconnecting: true), .failed(reason), "\(failure)")
        }
    }

    // MARK: Screen Time

    func testScreenTimeTurnedOffIsSaved() {
        XCTAssertEqual(ScreenTimeAccess.change(saved: true, systemAllows: false, setupFinished: true), false)
    }

    func testScreenTimeTurnedBackOnIsSaved() {
        XCTAssertEqual(ScreenTimeAccess.change(saved: false, systemAllows: true, setupFinished: true), true)
    }

    func testScreenTimeUnchangedSavesNothing() {
        XCTAssertNil(ScreenTimeAccess.change(saved: true, systemAllows: true, setupFinished: true))
        XCTAssertNil(ScreenTimeAccess.change(saved: false, systemAllows: false, setupFinished: true))
    }

    func testScreenTimeIsLeftToOnboardingUntilSetupFinishes() {
        XCTAssertNil(ScreenTimeAccess.change(saved: false, systemAllows: true, setupFinished: false))
        XCTAssertNil(ScreenTimeAccess.change(saved: nil, systemAllows: true, setupFinished: true))
    }

    // MARK: Cards

    func testRegistrationCardWaitsForRepeatedFailures() {
        XCTAssertFalse(RegistrationCard.shows(failures: 0))
        XCTAssertFalse(RegistrationCard.shows(failures: RegistrationCard.repeatedFailures - 1))
        XCTAssertTrue(RegistrationCard.shows(failures: RegistrationCard.repeatedFailures))
    }

    func testAppsUnreadableCardFollowsTheLastLock() {
        var markers = DeviceMarkers()
        XCTAssertFalse(AppsUnreadableCard.shows(markers))
        markers.lastLock = LockOutcome(reason: .goalNotMet)
        XCTAssertFalse(AppsUnreadableCard.shows(markers))
        markers.lastLock = LockOutcome(reason: .appsUnreadable)
        XCTAssertTrue(AppsUnreadableCard.shows(markers))
    }

    func testEachCardHasItsFixture() {
        XCTAssertEqual(offers(.appsUnreadable), ["problem.appsUnreadable"])
        XCTAssertEqual(offers(.registrationFailing), ["problem.registration"])
        XCTAssertEqual(offers(.threeOfFive), [])
    }

    // MARK: Fixture fixes

    func testFixtureReconnectClearsTheProblem() async {
        let model = AppModel(source: FakeStore(.reconnectGitHub))
        XCTAssertEqual(model.problem, .reconnectGitHub)
        let outcome = await model.problemFixes.reconnect(1001)
        guard case .connected = outcome else { return XCTFail("\(outcome)") }
        model.reload()
        XCTAssertNil(model.problem)
    }

    func testFixtureConnectClearsTheProblem() async {
        let model = AppModel(source: FakeStore(.gitHubNotConnected))
        XCTAssertEqual(model.problem, .gitHubNotConnected)
        _ = await model.problemFixes.connect()
        model.reload()
        XCTAssertNil(model.problem)
        XCTAssertEqual(model.accounts.map(\.state), [.active])
    }

    func testFixtureRegistrationTryAgainClearsTheCard() {
        let model = AppModel(source: FakeStore(.registrationFailing))
        XCTAssertEqual(model.registrationFailures, RegistrationCard.repeatedFailures)
        model.problemFixes.tryRegistrationAgain()
        model.reload()
        XCTAssertEqual(model.registrationFailures, 0)
    }

    private func offers(_ fixture: Fixture) -> [String] {
        let model = AppModel(source: FakeStore(fixture))
        return [ProblemCards.appsUnreadable(model), ProblemCards.registrationFailing(model)].compactMap { $0?.id }
    }
}
