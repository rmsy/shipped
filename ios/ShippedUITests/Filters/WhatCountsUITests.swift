// WhatCountsUITests.swift
import XCTest

/// What counts and its pages: every change counts today again at once, a
/// change that locks apps again asks first, and a device that can't update
/// the repo list offers to reauthorize.
final class WhatCountsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Repos

    @MainActor
    func testTurningARepoOffCountsTodayAgain() {
        let app = launch("whatCounts", fixture: "twoAccounts")
        waitForLabel(element(app, "whatCounts.lede"), containing: "4 of 5")
        open("whatCounts.row.repos", in: app)
        open("whatCounts.owner.mona", in: app)
        flip(repo("mona/hello-world", in: app), to: "0")
        XCTAssertFalse(element(app, "whatCounts.lock").exists, "Already locked: nothing to ask")
        back(in: app)
        waitForLabel(element(app, "whatCounts.owner.mona"), containing: "5 of 7")
        back(in: app)
        waitForLabel(element(app, "whatCounts.lede"), containing: "2 of 5")
        waitForLabel(element(app, "whatCounts.row.repos"), containing: "11 of 14")
    }

    @MainActor
    func testAnOrgOffWithOneRepoLeftOn() {
        let app = launch("whatCounts", fixture: "twoAccounts")
        open("whatCounts.row.repos", in: app)
        open("whatCounts.owner.acme", in: app)
        flip(app.switches["whatCounts.org.switch"], to: "0")
        XCTAssertEqual(repo("acme/web", in: app).value as? String, "0", "Its repos follow it")
        flip(repo("acme/web", in: app), to: "1")
        XCTAssertEqual(app.switches["whatCounts.org.switch"].value as? String, "0")
        back(in: app)
        waitForLabel(element(app, "whatCounts.owner.acme"), containing: "1 of 7")
        back(in: app)
        waitForLabel(element(app, "whatCounts.lede"), containing: "4 of 5")
    }

    @MainActor
    func testTurningEverythingOffSaysNothingCounts() {
        let app = launch("whatCountsRepos", fixture: "twoAccounts")
        for owner in ["mona", "acme"] {
            XCTAssertFalse(element(app, "whatCounts.nothingCounts").exists)
            open("whatCounts.owner.\(owner)", in: app)
            flip(app.switches["whatCounts.org.switch"], to: "0")
            back(in: app)
        }
        XCTAssertTrue(element(app, "whatCounts.nothingCounts").waitForExistence(timeout: 5))
    }

    // MARK: Branches

    @MainActor
    func testChangingTheRule() {
        let app = launch("whatCounts", fixture: "twoAccounts")
        open("whatCounts.row.branches", in: app)
        let any = rule("anyBranch", in: app)
        XCTAssertTrue(any.waitForExistence(timeout: 5))
        XCTAssertTrue(rule("defaultBranchOnly", in: app).isSelected)
        any.tap()
        waitUntilSelected(any)
        XCTAssertFalse(rule("defaultBranchOnly", in: app).isSelected)
        app.buttons["whatCounts.branches.done"].tap()
        waitForLabel(element(app, "whatCounts.row.branches"), containing: "Any branch")
    }

    @MainActor
    func testARepoGetsItsOwnRuleAndGivesItBack() {
        let app = launch("whatCounts", fixture: "twoAccounts")
        open("whatCounts.row.branches", in: app)
        open("whatCounts.branches.add", in: app)
        let search = app.textFields["whatCounts.pick.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("zzz")
        XCTAssertTrue(element(app, "whatCounts.pick.noMatch").waitForExistence(timeout: 5))
        app.buttons["whatCounts.pick.clear"].tap()
        search.typeText("infra")
        XCTAssertTrue(app.buttons["whatCounts.pick.mona/site"].waitForNonExistence(timeout: 5))
        open("whatCounts.pick.acme/infra", in: app)

        let any = rule("anyBranch", in: app)
        XCTAssertTrue(element(app, "whatCounts.repoRule").waitForExistence(timeout: 5))
        XCTAssertFalse(any.isSelected, "No rule until one is chosen")
        XCTAssertFalse(app.buttons["whatCounts.repoRule.same"].exists)
        any.tap()
        waitUntilSelected(any)
        app.buttons["whatCounts.repoRule.done"].tap()

        open("whatCounts.ownRule.acme/infra", in: app)
        open("whatCounts.repoRule.same", in: app)
        XCTAssertTrue(app.buttons["whatCounts.branches.add"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["whatCounts.ownRule.acme/infra"].waitForNonExistence(timeout: 5))
    }

    // MARK: A change that locks apps again

    @MainActor
    func testTheSheetCancelledThenConfirmed() {
        let app = launch("whatCounts", fixture: "whatCountsMet")
        waitForLabel(element(app, "whatCounts.lede"), containing: "5 of 5")
        let coAuthored = app.switches["whatCounts.coAuthored"]
        flip(coAuthored, to: nil)
        let message = element(app, "whatCounts.lock.message")
        waitForLabel(message, containing: "4 of 5")
        app.buttons["whatCounts.lock.cancel"].tap()
        XCTAssertTrue(message.waitForNonExistence(timeout: 5))
        waitForValue(coAuthored, "1")
        waitForLabel(element(app, "whatCounts.lede"), containing: "5 of 5")

        flip(coAuthored, to: nil)
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        app.buttons["whatCounts.lock.confirm"].tap()
        XCTAssertTrue(message.waitForNonExistence(timeout: 5))
        waitForValue(coAuthored, "0")
        waitForLabel(element(app, "whatCounts.lede"), containing: "4 of 5")
    }

    /// "Use the same rule as other repos" asks, then closes the page once
    /// the sheet has gone.
    @MainActor
    func testTakingARuleAwayThatLocksAppsAsksThenCloses() {
        let app = launch("whatCountsBranches", fixture: "whatCountsMet")
        open("whatCounts.ownRule.mona/dotfiles", in: app)
        open("whatCounts.repoRule.same", in: app)
        waitForLabel(element(app, "whatCounts.lock.message"), containing: "3 of 5")
        app.buttons["whatCounts.lock.confirm"].tap()
        XCTAssertTrue(app.buttons["whatCounts.branches.add"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["whatCounts.ownRule.mona/dotfiles"].exists)
    }

    // MARK: Updating the list

    @MainActor
    func testADeviceThatCannotUpdateReauthorizes() {
        let app = launch("whatCountsReposOld", fixture: "repoListOld")
        let updated = element(app, "whatCounts.repos.updated")
        waitForLabel(updated, containing: "yesterday")
        XCTAssertTrue(app.buttons["whatCounts.repos.reauthorize"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["whatCounts.repos.choose"].exists)
        open("whatCounts.repos.reauthorize", in: app)
        XCTAssertTrue(app.buttons["whatCounts.repos.choose"].waitForExistence(timeout: 5))
        waitForLabel(updated, containing: "today")
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ scene: String, fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", scene, "-fixture", fixture]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func open(_ identifier: String, in app: XCUIApplication) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), identifier)
        button.tap()
    }

    @MainActor
    private func back(in app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    @MainActor
    private func repo(_ fullName: String, in app: XCUIApplication) -> XCUIElement {
        app.switches["whatCounts.repo.\(fullName)"]
    }

    @MainActor
    private func rule(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["whatCounts.rule.\(name)"]
    }

    /// Taps the switch itself, at the row's trailing end, and waits for its
    /// new value, if one is given.
    @MainActor
    private func flip(_ toggle: XCUIElement, to value: String?) {
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        if let value { waitForValue(toggle, value) }
    }

    @MainActor
    private func waitForValue(_ toggle: XCUIElement, _ value: String) {
        wait(for: toggle, NSPredicate(format: "value == %@", value))
    }

    @MainActor
    private func waitUntilSelected(_ element: XCUIElement) {
        wait(for: element, NSPredicate(format: "selected == true"))
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, containing text: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), text)
        wait(for: element, NSPredicate(format: "label CONTAINS %@", text))
    }

    @MainActor
    private func wait(for element: XCUIElement, _ predicate: NSPredicate) {
        let found = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [found], timeout: 5), .completed,
                       "\(element.label) \(String(describing: element.value)): not \(predicate)")
    }
}
