// ConnectFailureTextTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The one message every connect screen shows for each way the connect step
/// can fail, and the fake they share on a device that isn't set up yet.
@MainActor
final class ConnectFailureTextTests: XCTestCase {
    func testEachFailureHasItsMessage() {
        let expected: [(GitHubConnect.Failure, String)] = [
            (.offline, "You’re offline. Try again once you’re connected."),
            (.gitHubRefused, "GitHub didn’t sign you in. Try again."),
            (.signInFailed, "Signing in didn’t finish. Try again."),
            (.otherAccount, "Sign in to GitHub as that account, then try again."),
            (.tryLater, "Too many tries. Try again in a few minutes."),
            (.server, "Couldn’t connect the account. Try again."),
            (.notSaved, "Couldn’t connect the account. Try again."),
            (.notLinked, "That account is no longer connected."),
        ]
        for (failure, message) in expected {
            XCTAssertEqual(ConnectFailureText.message(for: .failed(failure)), message, "\(failure)")
        }
        XCTAssertEqual(ConnectFailureText.message(for: .appNotInstalled),
                       "Install Shipped’s GitHub App on that account, then try again.")
    }

    func testSigningInAsAnotherAccountNamesTheOneToSignInAs() {
        XCTAssertEqual(ConnectFailureText.message(for: .failed(.otherAccount), login: "mona-at-acme"),
                       "Sign in to GitHub as mona-at-acme, then try again.")
    }

    func testNothingIsSaidUnlessItFailed() {
        let mona = LinkedAccount(id: 1001, login: "mona", linkedAt: .distantPast, changedAt: .distantPast)
        for outcome: GitHubConnect.Outcome in [.connected(mona), .alreadyLinked(mona), .cancelled] {
            XCTAssertNil(ConnectFailureText.message(for: outcome), "\(outcome)")
        }
    }

    /// Onboarding connects before setup: an account linked by another device
    /// would start the second-device flow instead.
    func testTheFakeConnectsAsThisDeviceBeforeSetup() async throws {
        let model = AppModel(source: FakeStore(.notSetUp))
        let device = try XCTUnwrap(model.device)
        let fake = FakeGitHubAccounts(model: model, failingFirst: [.cancelled, .appNotInstalled])
        let first = await fake.connect()
        XCTAssertEqual(first, .cancelled)
        let second = await fake.connect()
        XCTAssertEqual(second, .appNotInstalled)
        let third = await fake.connect()
        guard case .connected(let added) = third else { return XCTFail("\(third)") }
        XCTAssertEqual(added.connectedBy, device.deviceID)
        XCTAssertEqual(model.accounts, [added])
    }
}
