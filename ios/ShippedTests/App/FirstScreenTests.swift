// FirstScreenTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// A fixture's data, in the current time zone.
private func snapshot(_ fixture: Fixture) -> AppSnapshot {
    fixture.snapshot(now: Fixture.now(in: .current), timeZone: .current)
}

/// What shows first: not set up, a second device, set up.
@MainActor
final class FirstScreenTests: XCTestCase {

    func testANewInstallShowsOnboarding() {
        XCTAssertEqual(FirstScreen.decide(snapshot(.notSetUp)), .onboarding)
    }

    func testDataFromAnotherDeviceShowsTheSecondDeviceFlow() {
        XCTAssertEqual(FirstScreen.decide(snapshot(.secondDevice)), .secondDevice)
    }

    func testASetUpDeviceShowsTheTabs() {
        for fixture in Fixture.allCases where fixture != .notSetUp && fixture != .secondDevice {
            XCTAssertEqual(FirstScreen.decide(snapshot(fixture)), .tabs, "\(fixture)")
        }
    }

    func testAnAccountThisDeviceConnectedDuringOnboardingStaysInOnboarding() {
        var data = snapshot(.threeOfFive)
        data.setupFinished = false
        XCTAssertEqual(FirstScreen.decide(data), .onboarding)
    }

    func testAnAccountWithNoDeviceCountsAsAnotherDevice() {
        var data = snapshot(.notSetUp)
        data.settings.accounts = snapshot(.threeOfFive).settings.accounts
        data.settings.accounts[0].connectedBy = nil
        XCTAssertEqual(FirstScreen.decide(data), .secondDevice)
    }

    func testARemovedAccountFromAnotherDeviceDoesNotCount() {
        var data = snapshot(.secondDevice)
        for index in data.settings.accounts.indices {
            data.settings.accounts[index].removedAt = Fixture.now(in: .current)
        }
        XCTAssertEqual(FirstScreen.decide(data), .onboarding)
    }

    func testAFlowStaysUntilItFinishes() {
        var data = snapshot(.notSetUp)
        data.setupFinished = true
        XCTAssertEqual(FirstScreen.next(after: .onboarding, data), .onboarding)
        XCTAssertEqual(FirstScreen.next(after: .secondDevice, data), .secondDevice)
    }

    func testOnboardingGivesWayToTheSecondDeviceFlowWhenICloudDataArrives() {
        XCTAssertEqual(FirstScreen.next(after: .onboarding, snapshot(.secondDevice)), .secondDevice)
    }

    func testTheTabsFollowTheData() {
        XCTAssertEqual(FirstScreen.next(after: .tabs, snapshot(.threeOfFive)), .tabs)
        XCTAssertEqual(FirstScreen.next(after: .tabs, snapshot(.notSetUp)), .onboarding)
    }
}

/// Which problem screen shows over the tabs.
@MainActor
final class ProblemTests: XCTestCase {

    func testEachProblemFixtureShowsItsScreen() {
        XCTAssertEqual(Problem.current(snapshot(.screenTimeOff)), .screenTimeOff)
        XCTAssertEqual(Problem.current(snapshot(.gitHubNotConnected)), .gitHubNotConnected)
        XCTAssertEqual(Problem.current(snapshot(.appNotInstalled)), .gitHubNotConnected)
        XCTAssertEqual(Problem.current(snapshot(.reconnectGitHub)), .reconnectGitHub)
    }

    func testOneAccountInstalledNowhereAndOneNeedingReconnectAsksToReconnect() {
        var data = snapshot(.twoAccounts)
        data.settings.accounts[0].state = .appNotInstalled
        data.settings.accounts[1].state = .needsReconnect
        XCTAssertEqual(Problem.current(data), .reconnectGitHub)
    }

    func testOneAccountOfTwoInstalledNowhereShowsNoScreen() {
        var data = snapshot(.twoAccounts)
        data.settings.accounts[0].state = .appNotInstalled
        XCTAssertNil(Problem.current(data))
    }

    func testCardProblemsAndEverydayStatesShowNoScreen() {
        let screens: Set<Fixture> = [.screenTimeOff, .gitHubNotConnected, .appNotInstalled, .reconnectGitHub]
        for fixture in Fixture.allCases where !screens.contains(fixture) {
            XCTAssertNil(Problem.current(snapshot(fixture)), "\(fixture)")
        }
    }

    func testOneAccountOfTwoNeedingReconnectShowsNoScreen() {
        var data = snapshot(.twoAccounts)
        data.settings.accounts[0].state = .needsReconnect
        XCTAssertNil(Problem.current(data))
    }

    func testScreenTimeComesFirst() {
        var data = snapshot(.reconnectGitHub)
        data.device?.screenTimeAllowed = false
        XCTAssertEqual(Problem.current(data), .screenTimeOff)
    }
}
