// AccountsUITests.swift
import XCTest

/// GitHub accounts in Settings, on fixtures with GitHub and the Worker
/// faked: the list with today's commits, adding (and adding again), removing
/// after one confirmation, reconnecting, reauthorizing, a failure tried
/// again, and removing the last account.
final class AccountsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// `scene` alone on `fixture`, or the whole app when `scene` is nil.
    @MainActor
    private func launch(_ scene: String?, fixture: String = "twoAccounts") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = (scene.map { ["-scene", $0] } ?? []) + ["-fixture", fixture]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func row(_ app: XCUIApplication, _ login: String) -> XCUIElement {
        element(app, "accounts.row.\(login)")
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, containing text: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        let found = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text),
                                              object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [found], timeout: 5), .completed,
                       "\(element.label): no \(text)", file: file, line: line)
    }

    /// Opens `login`'s menu and picks Remove account: the confirmation.
    @MainActor
    private func askToRemove(_ login: String, in app: XCUIApplication) -> XCUIElement {
        row(app, login).tap()
        let item = app.buttons["Remove account"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        return alert
    }

    /// Asks to remove `login`'s account and confirms.
    @MainActor
    private func remove(_ login: String, in app: XCUIApplication) {
        let alert = askToRemove(login, in: app)
        XCTAssertTrue(alert.label.contains("Remove \(login)?"), alert.label)
        XCTAssertTrue(alert.staticTexts["Its commits stop counting on all your devices. Your history stays."].exists)
        XCTAssertEqual(alert.buttons.count, 2, "One confirmation, no other choice")
        alert.buttons["Remove account"].tap()
    }

    @MainActor
    func testTwoAccountsShowTodaysCommitsAndAdd() {
        let app = launch("accounts")
        XCTAssertTrue(row(app, "mona").waitForExistence(timeout: 15))
        XCTAssertTrue(row(app, "mona").label.contains("2 commits today"), row(app, "mona").label)
        XCTAssertTrue(row(app, "mona-at-acme").label.contains("2 commits today"))
        XCTAssertTrue(app.buttons["accounts.add"].exists)
        XCTAssertFalse(element(app, "accounts.fix.mona").exists, "Nothing to fix")
    }

    @MainActor
    func testAddingEndsOnAddedThenAddingAgainSaysItIsConnected() {
        let app = launch("accounts")
        let add = app.buttons["accounts.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()

        let added = element(app, "accounts.added")
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["mona-oss added."].exists)
        app.buttons["accounts.added.done"].tap()
        XCTAssertTrue(added.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row(app, "mona-oss").waitForExistence(timeout: 5))

        add.tap()
        let notice = element(app, "accounts.notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        waitForLabel(notice, containing: "mona-oss is already connected.")
        XCTAssertFalse(app.buttons["accounts.retry"].exists, "Nothing to try again")
        XCTAssertFalse(added.exists)
    }

    @MainActor
    func testRemovingAsksOnceThenTheAccountGoes() {
        let app = launch("accounts")
        XCTAssertTrue(row(app, "mona-at-acme").waitForExistence(timeout: 15))
        remove("mona-at-acme", in: app)
        XCTAssertTrue(row(app, "mona-at-acme").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row(app, "mona").exists)
    }

    @MainActor
    func testCancellingARemovalKeepsTheAccount() {
        let app = launch("accounts")
        XCTAssertTrue(row(app, "mona").waitForExistence(timeout: 15))
        let alert = askToRemove("mona", in: app)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row(app, "mona").exists)
    }

    @MainActor
    func testAnAccountToReconnectShowsNotConnectedUntilReconnected() {
        let app = launch("accounts", fixture: "accountToReconnect")
        let acme = row(app, "mona-at-acme")
        XCTAssertTrue(acme.waitForExistence(timeout: 15))
        XCTAssertTrue(acme.label.contains("Not connected"), acme.label)
        XCTAssertTrue(row(app, "mona").label.contains("2 commits today"), "The other account still works")

        let reconnect = app.buttons["accounts.fix.mona-at-acme"]
        XCTAssertTrue(reconnect.label.contains("Reconnect"), reconnect.label)
        reconnect.tap()
        XCTAssertTrue(reconnect.waitForNonExistence(timeout: 5))
        waitForLabel(acme, containing: "2 commits today")
        XCTAssertFalse(element(app, "accounts.added").exists, "Reconnected, not added")
    }

    @MainActor
    func testAnAccountWhoseKeyHasNotArrivedOffersReauthorizing() {
        let app = launch("accountsReauthorize")
        let acme = row(app, "mona-at-acme")
        XCTAssertTrue(acme.waitForExistence(timeout: 15))
        XCTAssertTrue(acme.label.contains("Not connected"), acme.label)
        let reauthorize = app.buttons["accounts.fix.mona-at-acme"]
        XCTAssertTrue(reauthorize.label.contains("Reauthorize GitHub"), reauthorize.label)
        reauthorize.tap()
        XCTAssertTrue(reauthorize.waitForNonExistence(timeout: 5))
        waitForLabel(acme, containing: "2 commits today")
    }

    @MainActor
    func testAFailedAddSaysWhyAndTriesAgain() {
        let app = launch("accountsConnectFails")
        let add = app.buttons["accounts.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let notice = element(app, "accounts.notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        waitForLabel(notice, containing: "offline")
        XCTAssertFalse(app.buttons["accounts.retry"].exists, "Add account is the way to try again")
        add.tap()
        XCTAssertTrue(element(app, "accounts.added").waitForExistence(timeout: 5))
    }

    @MainActor
    func testAFailedRemovalSaysSoAndTriesAgain() {
        let app = launch("accountsRemoveFails")
        XCTAssertTrue(row(app, "mona-at-acme").waitForExistence(timeout: 15))
        remove("mona-at-acme", in: app)
        let notice = element(app, "accounts.notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        waitForLabel(notice, containing: "Couldn’t remove mona-at-acme.")
        XCTAssertTrue(row(app, "mona-at-acme").exists)
        app.buttons["accounts.retry"].tap()
        XCTAssertTrue(row(app, "mona-at-acme").waitForNonExistence(timeout: 5))
        XCTAssertFalse(notice.exists)
    }

    /// The whole app: Settings, GitHub accounts, then removing the only
    /// account shows "GitHub isn't connected" in place of the tabs.
    @MainActor
    func testRemovingTheLastAccountShowsGitHubNotConnected() {
        let app = launch(nil, fixture: "threeOfFive")
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 15))
        tabBar.buttons.element(boundBy: 2).tap()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let accounts = app.buttons["settings.row.accounts"]
        XCTAssertTrue(accounts.waitForExistence(timeout: 5))
        accounts.tap()

        XCTAssertTrue(row(app, "mona").waitForExistence(timeout: 5))
        remove("mona", in: app)
        XCTAssertTrue(element(app, "root.problem").waitForExistence(timeout: 5))
        XCTAssertFalse(tabBar.exists)
    }
}
