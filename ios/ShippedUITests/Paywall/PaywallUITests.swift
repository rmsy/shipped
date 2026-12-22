// PaywallUITests.swift
import StoreKitTest
import XCTest

/// The paywall against the StoreKit test file (`Shipped.storekit`): buying
/// each plan, cancelling, a failed purchase, Ask to Buy and restoring. The
/// scene opens alone on a fixture with `-storeKit`, so it buys through
/// StoreKit and writes nothing to the store; `-notifications` sets what iOS
/// says about notifications, and a demo prompt stands in for Apple's.
/// Outside onboarding a finished paywall shows the `paywall.done` marker.
final class PaywallUITests: XCTestCase {
    private var session: SKTestSession!

    private static let yearly = "me.isaacmoore.shipped.yearly"

    override func setUpWithError() throws {
        continueAfterFailure = false
        // Beside this folder, so the session needs no copy in the bundle.
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Shipped.storekit")
        session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    override func tearDown() async throws {
        try await session?.setSimulatedError(nil, forAPI: .purchase)
        session?.resetToDefaultState()
        session?.clearTransactions()
    }

    @MainActor
    func testBuyingYearlyStartsTheTrialAndAsksForTheReminderAfterNever() {
        // A new user's notification choice is Never.
        let app = launch(fixture: "notSetUp", notifications: "notAsked")
        XCTAssertEqual(headline(app), "7 days free, then $29.99 a year.")
        XCTAssertEqual(app.buttons["paywall.subscribe"].label, "Start my free week")
        XCTAssertTrue(app.buttons["paywall.plan.yearly"].isSelected)

        app.buttons["paywall.subscribe"].tap()
        let notNow = app.buttons["paywall.reminder.notNow"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["paywall.reminder.allow"].exists)
        notNow.tap()
        expectDone(app)
    }

    @MainActor
    func testAllowingTheReminderAsksIOSAndFinishes() {
        let app = launchAtTheReminder()
        app.buttons["paywall.reminder.allow"].tap()
        app.answerFakePrompt("Allow")
        expectDone(app)
    }

    @MainActor
    func testDecliningTheReminderAsksIOSAndFinishes() {
        let app = launchAtTheReminder()
        app.buttons["paywall.reminder.allow"].tap()
        app.answerFakePrompt("Don’t Allow")
        expectDone(app)
    }

    @MainActor
    func testTheReminderIsNotAskedForWhenNotificationsAreAllowedOrChosen() {
        // Never, but iOS already allows notifications.
        var app = launch(fixture: "notSetUp", notifications: "allowed")
        app.buttons["paywall.subscribe"].tap()
        expectDone(app)
        XCTAssertFalse(app.buttons["paywall.reminder.notNow"].exists)
        app.terminate()
        session.clearTransactions()

        // Big moments: step 11 asked already.
        app = launch(fixture: "firstDay", notifications: "notAsked")
        app.buttons["paywall.subscribe"].tap()
        expectDone(app)
        XCTAssertFalse(app.buttons["paywall.reminder.notNow"].exists)
    }

    @MainActor
    func testBuyingMonthlyAsksNothingMore() {
        let app = launch(fixture: "notSetUp", notifications: "notAsked")
        app.buttons["paywall.plan.monthly"].tap()
        XCTAssertTrue(app.buttons["paywall.plan.monthly"].isSelected)
        XCTAssertEqual(headline(app), "$4.99 a month.")
        XCTAssertEqual(app.staticTexts["paywall.detail"].label, "Renews every month.")
        XCTAssertEqual(app.buttons["paywall.subscribe"].label, "Subscribe")

        app.buttons["paywall.subscribe"].tap()
        expectDone(app)
        XCTAssertFalse(app.buttons["paywall.reminder.notNow"].exists)
    }

    @MainActor
    func testCancellingStaysWithoutAMessage() async throws {
        // StoreKit 2's own cancel. The older `failureError = .paymentCancelled`
        // reaches StoreKit 2 as a failure, not as the user saying no.
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        let app = launch(fixture: "notSetUp", notifications: "notAsked")
        app.buttons["paywall.subscribe"].tap()
        XCTAssertTrue(app.buttons["paywall.subscribe"].waitForEnabled(timeout: 20))
        XCTAssertFalse(app.staticTexts["paywall.message"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["paywall.done"].exists)
    }

    @MainActor
    func testAFailedPurchaseSaysSoAndStays() {
        session.failTransactionsEnabled = true
        session.failureError = .unknown
        let app = launch(fixture: "notSetUp", notifications: "notAsked")
        app.buttons["paywall.subscribe"].tap()
        let message = app.staticTexts["paywall.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertEqual(message.label, "The purchase didn’t go through. Try again.")
        XCTAssertTrue(app.buttons["paywall.subscribe"].isEnabled)
    }

    @MainActor
    func testAskToBuyWaitsThenGoesOnOnceApproved() throws {
        session.askToBuyEnabled = true
        let app = launch(fixture: "notSetUp", notifications: "allowed")
        app.buttons["paywall.subscribe"].tap()
        let message = app.staticTexts["paywall.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertEqual(message.label, "Waiting for approval. This goes on once it’s approved.")
        XCTAssertFalse(app.descendants(matching: .any)["paywall.done"].exists)

        let pending = try XCTUnwrap(session.allTransactions().last)
        try session.approveAskToBuyTransaction(identifier: pending.identifier)
        expectDone(app)
    }

    @MainActor
    func testRestoreFindsASubscriptionBoughtBefore() throws {
        try session.buyProduct(productIdentifier: Self.yearly)
        let app = launch(fixture: "notSetUp", notifications: "notAsked")
        app.buttons["paywall.restore"].tap()
        expectDone(app)
    }

    @MainActor
    func testRestoreWithNothingOrAnExpiredSubscriptionSaysSo() throws {
        var app = launch(fixture: "notSetUp", notifications: "notAsked")
        app.buttons["paywall.restore"].tap()
        let message = app.staticTexts["paywall.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertEqual(message.label, "No subscription to restore.")
        app.terminate()

        try session.buyProduct(productIdentifier: Self.yearly)
        try session.expireSubscription(productIdentifier: Self.yearly)
        app = launch(fixture: "notSetUp", notifications: "notAsked")
        app.buttons["paywall.restore"].tap()
        XCTAssertTrue(app.staticTexts["paywall.message"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.descendants(matching: .any)["paywall.done"].exists)
    }

    // MARK: Helpers

    /// The paywall alone on `fixture`, buying through StoreKit, with the
    /// plans loaded.
    @MainActor
    private func launch(fixture: String, notifications: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "paywall", "-fixture", fixture, "-storeKit", "-notifications", notifications]
        app.launch()
        XCTAssertTrue(app.staticTexts["paywall.headline"].waitForExistence(timeout: 20), "The plans didn't load")
        return app
    }

    /// The reminder's step, reached by starting the yearly trial on Never
    /// with iOS not asked yet.
    @MainActor
    private func launchAtTheReminder() -> XCUIApplication {
        let app = launch(fixture: "notSetUp", notifications: "notAsked")
        app.buttons["paywall.subscribe"].tap()
        XCTAssertTrue(app.buttons["paywall.reminder.allow"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.alerts.firstMatch.exists, "Asked before the user said to")
        return app
    }

    @MainActor
    private func headline(_ app: XCUIApplication) -> String {
        app.staticTexts["paywall.headline"].label
    }

    @MainActor
    private func expectDone(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.descendants(matching: .any)["paywall.done"].waitForExistence(timeout: 20),
                      "The paywall didn't finish", file: file, line: line)
    }
}

private extension XCUIElement {
    func waitForEnabled(timeout: TimeInterval) -> Bool {
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: self)
        return XCTWaiter().wait(for: [enabled], timeout: timeout) == .completed
    }
}
