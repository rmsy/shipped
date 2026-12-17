// CardsUITests.swift
import XCTest

/// The cards on Today (#122): commits that didn't count and its two
/// dismissals, on Today's own slot; the outage banner on and off, a
/// message and its dismissal, and malformed Remote Config, on the cards
/// scene, which reads Remote Config from `-remoteFlag <key> <value>`.
final class CardsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTodayShowsTheCardAndNotMyEmailHidesIt() {
        let app = launch(["-scene", "today", "-fixture", "commitsDidntCount"])
        let title = app.staticTexts["cards.uncounted.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertTrue(title.label.hasPrefix("2 commits"), title.label)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "me@old-laptop.local"))
            .firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["cards.uncounted.openSettings"].exists)

        app.buttons["cards.uncounted.notMine"].tap()
        XCTAssertTrue(gone(title))
    }

    @MainActor
    func testDontShowAgainHidesTheCard() {
        let app = launch(["-scene", "today", "-fixture", "commitsDidntCount"])
        let title = app.staticTexts["cards.uncounted.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))

        app.buttons["cards.uncounted.off"].tap()
        XCTAssertTrue(gone(title))
    }

    @MainActor
    func testTheOutageBannerOnAndOff() {
        let on = launch(cards(["github_outage", "true"]))
        XCTAssertTrue(outage(in: on).waitForExistence(timeout: 15))
        on.terminate()

        let off = launch(cards(["github_outage", "false"]))
        XCTAssertTrue(off.staticTexts["cards.uncounted.title"].waitForExistence(timeout: 15))
        XCTAssertFalse(outage(in: off).exists)
    }

    @MainActor
    func testTheOutageBannerShowsTheConfigsText() {
        let app = launch(cards(["github_outage", "true", "github_outage_text", #"{"en": "Pushes are running late."}"#]))
        let text = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Pushes are running late.")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 15))
    }

    @MainActor
    func testMalformedConfigShowsNothing() {
        let app = launch(cards([
            "github_outage", "true",
            "github_outage_text", "{\"en\": ",
            "message", #"{"id": "x", "copy": {"en": {"title": "Hi"}}}"#,
        ]))
        XCTAssertTrue(app.staticTexts["cards.uncounted.title"].waitForExistence(timeout: 15))
        XCTAssertFalse(outage(in: app).exists)
        XCTAssertFalse(app.buttons["cards.message.dismiss"].exists)
    }

    @MainActor
    func testAMessageShowsAndStaysDismissed() {
        let message = #"""
        {"id": "news-1", "link": "https://example.com", "copy": {"en": {"title": "Some news", "text": "Read it."}}}
        """#
        let app = launch(cards(["message", message]))
        let dismiss = app.buttons["cards.message.dismiss"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Some news"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["cards.message.link"].exists)

        dismiss.tap()
        XCTAssertTrue(gone(app.staticTexts["Some news"]))
    }

    // MARK: Helpers

    /// The cards scene on the didn't-count fixture, with `pairs` as
    /// Remote Config: key, value, key, value.
    private func cards(_ pairs: [String]) -> [String] {
        var arguments = ["-scene", "cards", "-fixture", "commitsDidntCount"]
        for index in stride(from: 0, to: pairs.count - 1, by: 2) {
            arguments += ["-remoteFlag", pairs[index], pairs[index + 1]]
        }
        return arguments
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    private func outage(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "GitHub is having problems")).firstMatch
    }

    @MainActor
    private func gone(_ element: XCUIElement) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 5) == .completed
    }
}
