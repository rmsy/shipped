// FeedbackDetailsTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The details a feedback email carries: what support needs, and nothing
/// that names the user, their accounts, repos or work.
final class FeedbackDetailsTests: XCTestCase {
    private let timeZone = TimeZone(identifier: "America/Chicago") ?? .current
    private let context = FeedbackDetails.Context(
        appVersion: "1.0", build: "42", system: "18.2.1", model: "iPhone17,1",
        locale: "de_DE", language: "de"
    )

    private func snapshot(_ fixture: Fixture) -> AppSnapshot {
        fixture.snapshot(now: Fixture.now(in: timeZone), timeZone: timeZone)
    }

    func testTheBlockHasWhatSupportNeeds() {
        let details = FeedbackDetails(snapshot: snapshot(.twoAccounts), context: context)
        XCTAssertEqual(details.lines.map(\.name), [
            "App", "iOS", "Device", "Locale", "Language", "Goal", "Day end", "Days",
            "Branch rule", "Notifications", "Accounts", "Screen Time",
        ])
        XCTAssertEqual(details.text, """
        App: 1.0 (42)
        iOS: 18.2.1
        Device: iPhone17,1
        Locale: de_DE
        Language: de
        Goal: 5
        Day end: 04:00
        Days: mon tue wed thu fri
        Branch rule: defaultBranchOnly
        Notifications: bigMoments
        Accounts: 2
        Screen Time: allowed
        """)
    }

    func testAccountsCountOnlyLinkedOnesAndSayHowManyToReconnect() {
        var data = snapshot(.twoAccounts)
        data.settings.accounts[0].state = .needsReconnect
        data.settings.accounts.append(LinkedAccount(id: 3003, login: "gone", linkedAt: .distantPast,
                                                    removedAt: .distantPast, changedAt: .distantPast))
        let details = FeedbackDetails(snapshot: data, context: context)
        XCTAssertEqual(details.lines.first { $0.name == "Accounts" }?.value, "2, 1 to reconnect")
    }

    func testOtherSettingsReadAsTheyAre() {
        var data = snapshot(.threeOfFive)
        let changed = Date(timeIntervalSince1970: 0)
        data.settings.dayEnd = Stamped(DayEnd(minutesAfterMidnight: 23 * 60 + 30) ?? .fourAM, changedAt: changed)
        data.settings.countingDays = Stamped(CountingDays([.sunday, .saturday]) ?? .weekdays, changedAt: changed)
        data.settings.branchRule = Stamped(.anyBranch, changedAt: changed)
        data.settings.notifications = Stamped(.never, changedAt: changed)
        data.device?.screenTimeAllowed = false
        let text = FeedbackDetails(snapshot: data, context: context).text
        XCTAssertTrue(text.contains("Day end: 23:30"), text)
        XCTAssertTrue(text.contains("Days: sat sun"), text)
        XCTAssertTrue(text.contains("Branch rule: anyBranch"), text)
        XCTAssertTrue(text.contains("Notifications: never"), text)
        XCTAssertTrue(text.contains("Screen Time: not allowed"), text)
    }

    func testANewPhoneHasNoScreenTimeYet() {
        XCTAssertEqual(FeedbackDetails.screenTime(nil), "not set up")
        XCTAssertEqual(FeedbackDetails.clock(DayEnd(minutesAfterMidnight: 5) ?? .fourAM), "00:05")
    }

    /// Given a snapshot holding every kind of private thing, neither the
    /// details nor the email they go in contain any of it.
    func testTheBlockNeverNamesTokensKeysAccountsReposEmailsOrMessages() throws {
        var data = snapshot(.twoAccounts)
        let changed = Date(timeIntervalSince1970: 0)
        data.settings.accounts.append(LinkedAccount(id: 4004, login: "secret-login", linkedAt: changed,
                                                    changedAt: changed))
        data.settings.ownerSwitches["secret-org"] = Stamped(false, changedAt: changed)
        data.settings.repoSwitches["secret-org/secret-repo"] = Stamped(true, changedAt: changed)
        data.settings.repoBranchRules["mona/private-rules"] = Stamped(.anyBranch, changedAt: changed)
        data.settings.uncountedEmailsDismissed["mona@example.org"] = changed
        data.device?.pushToken = "a1b2c3d4e5f6push"

        var forbidden: Set<String> = [
            "secret-login", "secret-org", "secret-repo", "private-rules", "mona@example.org", "@",
            "a1b2c3d4e5f6push",
        ]
        forbidden.formUnion(data.settings.accounts.map(\.login))
        let commits = data.days.flatMap(\.commits)
        XCTAssertFalse(commits.isEmpty, "The fixture has commits to leave out")
        for commit in commits {
            forbidden.insert(commit.repo)
            forbidden.formUnion(commit.repo.split(separator: "/").map(String.init))
            if let line = commit.messageLine { forbidden.insert(line) }
            forbidden.insert(commit.id.rawValue)
        }
        if let device = data.device { forbidden.insert(device.deviceID.uuidString) }

        let details = FeedbackDetails(snapshot: data, context: context)
        let message = FeedbackMessage(kind: .feedback, details: details, locale: context.locale, to: "")
        for text in [details.text, message.body, message.copiedDetails, message.subject] {
            for secret in forbidden {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(secret), "\"\(secret)\" in \(text)")
            }
        }
    }

    func testATranslationSaysWhichLocaleInItsSubject() {
        let details = FeedbackDetails(snapshot: snapshot(.threeOfFive), context: context)
        let feedback = FeedbackMessage(kind: .feedback, details: details, locale: "de_DE")
        let translation = FeedbackMessage(kind: .translation, details: details, locale: "de_DE")
        XCTAssertFalse(feedback.subject.contains("de_DE"), feedback.subject)
        XCTAssertTrue(translation.subject.contains("de_DE"), translation.subject)
        XCTAssertEqual(feedback.to, HelpLinks.supportAddress)
        XCTAssertTrue(feedback.body.hasSuffix(details.text))
        XCTAssertTrue(feedback.body.hasPrefix("\n"), "Room to write above the details")
        XCTAssertTrue(translation.copiedDetails.hasPrefix(translation.subject))
        XCTAssertTrue(translation.copiedDetails.hasSuffix(details.text))
    }

    func testTranslationsAreOfferedOnlyOutsideEnglish() {
        XCTAssertFalse(HelpScreen.isEnglish("de"))
        XCTAssertFalse(HelpScreen.isEnglish("pt-BR"))
        XCTAssertTrue(HelpScreen.isEnglish("en"))
        XCTAssertTrue(HelpScreen.isEnglish("en-GB"))
    }
}
