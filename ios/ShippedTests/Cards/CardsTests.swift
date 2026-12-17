// CardsTests.swift
import XCTest
import SharedKit
@testable import Shipped

final class UncountedCardRuleTests: XCTestCase {
    private let mona: GitHubUserID = 1001
    private let start = Date(timeIntervalSince1970: 1_797_000_000)

    func testShowsTheLatestNotice() {
        let content = UncountedCardRule.content(notice: notice(), receivedAt: start, settings: settings(),
                                                days: [])
        XCTAssertEqual(content, UncountedCardContent(count: 2, emails: ["me@old-laptop.local"]))
    }

    func testNothingWithoutANotice() {
        XCTAssertNil(UncountedCardRule.content(notice: nil, receivedAt: nil, settings: settings(), days: []))
    }

    func testDontShowAgainTurnsItOff() {
        var settings = settings()
        UncountedCardRule.turnOff(in: &settings, at: start)
        XCTAssertEqual(settings.uncountedCardOff, Stamped(true, changedAt: start))
        XCTAssertNil(UncountedCardRule.content(notice: notice(), receivedAt: start, settings: settings, days: []))
    }

    func testNotMyEmailHidesThatEmailForGoodWithoutCase() {
        var settings = settings()
        UncountedCardRule.dismiss(["Me@Old-Laptop.local "], in: &settings, at: start)
        XCTAssertEqual(settings.uncountedEmailsDismissed, ["me@old-laptop.local": start])
        XCTAssertNil(UncountedCardRule.content(notice: notice(), receivedAt: start, settings: settings, days: []))
        // A later notice naming it again stays hidden.
        XCTAssertNil(UncountedCardRule.content(notice: notice(count: 5), receivedAt: start.addingTimeInterval(3600),
                                               settings: settings, days: []))
    }

    func testADismissedEmailLeavesTheOthers() {
        var settings = settings()
        UncountedCardRule.dismiss(["a@example.com"], in: &settings, at: start)
        let content = UncountedCardRule.content(
            notice: notice(emails: ["a@example.com", "b@example.com", "B@example.com"]),
            receivedAt: start, settings: settings, days: []
        )
        XCTAssertEqual(content?.emails, ["b@example.com"])
        // The notice's count may include the dismissed email's commits.
        XCTAssertEqual(content?.count, .some(nil))
    }

    func testARemovedAccountShowsNothing() {
        var settings = settings()
        settings.accounts[0].removedAt = start
        XCTAssertNil(UncountedCardRule.content(notice: notice(), receivedAt: start, settings: settings, days: []))
    }

    func testALaterCommitFromThatAccountClearsIt() {
        let later = day(commits: [commit("aaaaaaaaaaaa", at: start.addingTimeInterval(UncountedCardRule.clockMargin + 1))])
        XCTAssertNil(UncountedCardRule.content(notice: notice(), receivedAt: start, settings: settings(),
                                               days: [later]))
    }

    func testCommitsFromThePushThatBroughtItDontClearIt() {
        // Pushed with the notice, or stamped by a Worker clock a little ahead.
        let same = day(commits: [
            commit("aaaaaaaaaaaa", at: start.addingTimeInterval(-2)),
            commit("bbbbbbbbbbbb", at: start.addingTimeInterval(60)),
        ])
        XCTAssertNotNil(UncountedCardRule.content(notice: notice(), receivedAt: start, settings: settings(),
                                                  days: [same]))
    }

    func testACommitFromAnotherAccountDoesntClearIt() {
        let other = day(commits: [commit("aaaaaaaaaaaa", at: start.addingTimeInterval(3600), account: 2002)])
        XCTAssertNotNil(UncountedCardRule.content(notice: notice(), receivedAt: start, settings: settings(),
                                                  days: [other]))
    }

    func testTheFixtureShowsTheCard() {
        let snapshot = Fixture.commitsDidntCount.snapshot(now: Fixture.now(in: .current), timeZone: .current)
        let content = UncountedCardRule.content(
            notice: snapshot.deviceMarkers.uncounted, receivedAt: snapshot.deviceMarkers.uncountedReceivedAt,
            settings: snapshot.settings, days: snapshot.days
        )
        XCTAssertEqual(content?.count, 2)
    }

    private func notice(count: Int = 2, emails: [String] = ["me@old-laptop.local"]) -> UncountedNotice {
        UncountedNotice(account: mona, count: count, emails: emails)
    }

    private func settings() -> UserSettings {
        var settings = UserSettings.initial
        settings.accounts = [LinkedAccount(id: mona, login: "mona", linkedAt: start.addingTimeInterval(-86400),
                                           changedAt: start.addingTimeInterval(-86400))]
        return settings
    }

    private func commit(_ id: String, at time: Date, account: GitHubUserID? = nil) -> CommitRecord {
        CommitRecord(id: CommitID(rawValue: id)!, repo: "mona/hello-world", branch: "main", defaultBranch: "main",
                     accounts: [account ?? mona], receivedAt: time, landedAt: time, messageLine: nil)
    }

    private func day(commits: [CommitRecord]) -> DayRecord {
        DayRecord(day: DayKey(year: 2026, month: 12, day: 17)!, commits: commits)
    }
}

final class OutageBannerTests: XCTestCase {
    func testOffShowsNothing() {
        XCTAssertNil(OutageBanner.wording(on: false, config: #"{"en": "Down"}"#, languages: ["en"]))
    }

    func testOnWithoutTextShowsTheAppsOwn() {
        XCTAssertEqual(OutageBanner.wording(on: true, config: "", languages: ["en"]), .standard)
        XCTAssertEqual(OutageBanner.wording(on: true, config: "  ", languages: ["en"]), .standard)
    }

    func testTheTextInTheUsersLanguage() {
        let config = #"{"en": "Pushes are late.", "pt": "Atrasado."}"#
        XCTAssertEqual(OutageBanner.wording(on: true, config: config, languages: ["pt-BR", "en"]), .custom("Atrasado."))
        XCTAssertEqual(OutageBanner.wording(on: true, config: config, languages: ["en-GB"]), .custom("Pushes are late."))
    }

    func testWithoutTheUsersLanguageTheAppsOwnText() {
        XCTAssertEqual(OutageBanner.wording(on: true, config: #"{"fr": "En retard."}"#, languages: ["de-DE"]),
                       .standard)
    }

    func testMalformedShowsNothing() {
        for config in ["{", "[\"en\"]", #"{"en": 3}"#, #"{"en": ""}"#, "{}", "true"] {
            XCTAssertNil(OutageBanner.wording(on: true, config: config, languages: ["en"]), config)
        }
    }

    @MainActor
    func testTheFlagMustBeABoolean() {
        let model = AppModel(source: FakeStore(.threeOfFive))
        XCTAssertNotNil(OutageBanner.offer(model, .fixed(["github_outage": "true"])))
        XCTAssertNil(OutageBanner.offer(model, .fixed(["github_outage": "yes"])))
        XCTAssertNil(OutageBanner.offer(model, .fixed()))
    }
}

final class MessageBannerTests: XCTestCase {
    private let message = #"""
    {"id": "news-1", "link": "https://example.com/news",
     "copy": {"en": {"title": "Hello", "text": "Some news."},
              "pt-BR": {"title": "Olá", "text": "Novidades.", "linkTitle": "Ler"}}}
    """#

    func testReadsTheMessageInTheUsersLanguage() throws {
        let english = try XCTUnwrap(MessageBanner.parse(message, languages: ["en-US"]))
        XCTAssertEqual(english, MessageBanner(id: "news-1", title: "Hello", text: "Some news.",
                                              link: URL(string: "https://example.com/news"), linkTitle: nil))
        XCTAssertEqual(english.dismissalKey, "message.news-1")
        let portuguese = try XCTUnwrap(MessageBanner.parse(message, languages: ["pt_BR"]))
        XCTAssertEqual(portuguese.title, "Olá")
        XCTAssertEqual(portuguese.linkTitle, "Ler")
    }

    func testFallsBackToEnglish() {
        XCTAssertEqual(MessageBanner.parse(message, languages: ["ja-JP"])?.title, "Hello")
    }

    func testWithoutTheLanguageOrEnglishShowsNothing() {
        let french = #"{"id": "x", "copy": {"fr": {"title": "Salut", "text": "Nouvelles."}}}"#
        XCTAssertNil(MessageBanner.parse(french, languages: ["de"]))
        XCTAssertEqual(MessageBanner.parse(french, languages: ["fr-CA"])?.title, "Salut")
    }

    func testTheLinkIsOptional() {
        let plain = #"{"id": "x", "copy": {"en": {"title": "Hi", "text": "News."}}}"#
        XCTAssertNil(MessageBanner.parse(plain, languages: ["en"])?.link)
        XCTAssertNotNil(MessageBanner.parse(plain, languages: ["en"]))
    }

    func testMalformedShowsNothing() {
        let malformed = [
            "",
            "{}",
            "{",
            #"{"id": "", "copy": {"en": {"title": "Hi", "text": "News."}}}"#,
            #"{"id": "x", "copy": {}}"#,
            #"{"id": "x", "copy": {"en": {"title": "", "text": "News."}}}"#,
            #"{"id": "x", "copy": {"en": {"title": "Hi"}}}"#,
            #"{"id": "x", "link": "http://example.com", "copy": {"en": {"title": "Hi", "text": "News."}}}"#,
            #"{"id": "x", "link": "javascript:alert(1)", "copy": {"en": {"title": "Hi", "text": "News."}}}"#,
            #"{"id": "x", "link": 4, "copy": {"en": {"title": "Hi", "text": "News."}}}"#,
            #"{"id": "\#(String(repeating: "x", count: 65))", "copy": {"en": {"title": "Hi", "text": "News."}}}"#,
        ]
        for config in malformed {
            XCTAssertNil(MessageBanner.parse(config, languages: ["en"]), config)
        }
    }

    @MainActor
    func testADismissedMessageStaysDismissed() throws {
        let model = AppModel(source: FakeStore(.threeOfFive))
        model.reload()
        let flags = RemoteFlags.fixed(["message": message])
        XCTAssertNotNil(MessageBanner.offer(model, flags))
        var markers = model.syncedMarkers
        markers.dismissedMessages["message.news-1"] = Date()
        try model.save(.syncedMarkers(markers))
        XCTAssertNil(MessageBanner.offer(model, flags))
    }
}

final class LanguagePickTests: XCTestCase {
    func testMostPreferredFirstThenWithoutRegionOrScript() {
        let entries = ["en": 1, "zh-hans": 2, "pt": 3]
        XCTAssertEqual(LanguagePick.best(of: entries, for: ["zh-Hans-CN", "en"]), 2)
        XCTAssertEqual(LanguagePick.best(of: entries, for: ["de", "pt-BR", "en"]), 3)
        XCTAssertNil(LanguagePick.best(of: entries, for: ["de"]))
        XCTAssertNil(LanguagePick.best(of: entries, for: []))
    }
}

final class CardsSceneFlagsTests: XCTestCase {
    func testReadsEachRemoteFlagArgument() {
        let arguments = ["Shipped", "-scene", "cards", "-remoteFlag", "github_outage", "false",
                         "-remoteFlag", "message", "", "-remoteFlag", "dangling"]
        XCTAssertEqual(CardsSceneFlags.values(from: arguments), ["github_outage": "false", "message": ""])
        XCTAssertNil(CardsSceneFlags.values(from: ["Shipped", "-scene", "cards"]))
    }

    func testTheSampleShowsBothBanners() {
        XCTAssertNotNil(MessageBanner.parse(CardsSceneFlags.sample["message"] ?? "", languages: ["en"]))
        XCTAssertEqual(CardsSceneFlags.sample["github_outage"], "true")
    }
}
