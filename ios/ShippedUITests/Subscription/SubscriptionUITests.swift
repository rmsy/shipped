// SubscriptionUITests.swift
import StoreKitTest
import XCTest

/// A failed renewal and a subscription that ended (#124), on fixtures with
/// the whole app, so the shell decides what opens. Under `-storeKit` the
/// plans are bought through the StoreKit test file (`Shipped.storekit`),
/// and on a fixture what StoreKit reports goes into the fixture, as the
/// subscription service would write it to the store.
final class SubscriptionUITests: XCTestCase {
    private var session: SKTestSession!

    private static let monthly = "me.isaacmoore.shipped.monthly"

    override func setUpWithError() throws {
        continueAfterFailure = false
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Shipped.storekit")
        session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    override func tearDown() {
        session?.resetToDefaultState()
        session?.clearTransactions()
    }

    // MARK: Grace period

    /// Apple's billing grace period: Shipped works as normal, and Today
    /// says so once, with Apple's payment details.
    @MainActor
    func testTheGracePeriodWorksAndShowsThePaymentCardOnce() {
        let app = launch(fixture: "paymentProblem")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15), "Works as normal")
        XCTAssertFalse(element(app, "root.subscriptionEnded").exists)
        let card = element(app, "subscription.card")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["subscription.card.updatePayment"].exists)

        app.buttons["subscription.card.notNow"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
    }

    /// Settings › Subscription during the grace period: the board's page,
    /// with the day access ends, Apple's payment details and Manage.
    @MainActor
    func testThePaymentProblemPageOffersThePaymentDetails() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "subscription", "-fixture", "paymentProblem"]
        app.launch()
        let headline = app.staticTexts["subscription.headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 15))
        XCTAssertEqual(headline.label, "Your payment didn’t go through.")
        XCTAssertTrue(app.staticTexts["subscription.detail"].label.contains("December 26"))
        XCTAssertTrue(element(app, "subscription.plan").exists)
        XCTAssertTrue(element(app, "subscription.updatePayment").exists)
        XCTAssertTrue(app.buttons["subscription.manage"].exists)
        XCTAssertTrue(app.buttons["subscription.restore"].exists)
    }

    /// Lifetime access shows that, with nothing to manage.
    @MainActor
    func testLifetimeAccessHasNoPlanToManage() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "subscription", "-fixture", "lifetime"]
        app.launch()
        let headline = app.staticTexts["subscription.headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 15))
        XCTAssertEqual(headline.label, "You have lifetime access.")
        XCTAssertFalse(element(app, "subscription.plan").exists)
        XCTAssertFalse(app.buttons["subscription.manage"].exists)
        XCTAssertFalse(element(app, "subscription.updatePayment").exists)
    }

    // MARK: Ended

    /// Billing retry after the grace period counts as ended: the app opens
    /// on "Subscription ended", the streak is safe, and Apple's payment
    /// details are offered while Apple still retries.
    @MainActor
    func testBillingRetryAfterTheGracePeriodOpensOnTheEndedScreen() {
        let app = launch(fixture: "billingRetry")
        XCTAssertTrue(element(app, "root.subscriptionEnded").waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["subscription.ended.detail"].label.contains("streak is safe"))
        XCTAssertTrue(element(app, "subscription.ended.updatePayment").exists)
    }

    /// An expired subscription opens on the same screen, without the
    /// payment details: there's nothing left to collect.
    @MainActor
    func testAnExpiredSubscriptionOpensOnTheEndedScreen() {
        let app = launch(fixture: "subscriptionEnded")
        XCTAssertTrue(element(app, "root.subscriptionEnded").waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["subscription.resubscribe"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["subscription.plan.yearly"].exists)
        XCTAssertTrue(app.buttons["subscription.plan.monthly"].exists)
        XCTAssertTrue(element(app, "subscription.terms").exists)
        XCTAssertTrue(element(app, "subscription.privacy").exists)
        XCTAssertFalse(element(app, "subscription.ended.updatePayment").exists)
    }

    /// Resubscribing says first that today's apps lock again, then returns
    /// to Today.
    @MainActor
    func testResubscribingReturnsToToday() {
        let app = launch(fixture: "subscriptionEnded", storeKit: true)
        let resubscribe = app.buttons["subscription.resubscribe"]
        XCTAssertTrue(resubscribe.waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "subscription.ended.locksAgain").waitForExistence(timeout: 20),
                      "Thursday counts and nothing shipped yet")
        app.buttons["subscription.plan.monthly"].tap()
        XCTAssertTrue(app.buttons["subscription.plan.monthly"].isSelected)
        resubscribe.tap()
        expectToday(app)
    }

    /// Apple collects the payment during billing retry: the subscription
    /// works again without a new purchase, and the app returns to Today.
    /// A purchase made outside the app stands in for it: both reach the app
    /// as a transaction update.
    @MainActor
    func testAPaymentCollectedDuringBillingRetryReturnsToToday() throws {
        let app = launch(fixture: "billingRetry", storeKit: true)
        XCTAssertTrue(app.buttons["subscription.resubscribe"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["subscription.plan.monthly"].waitForExistence(timeout: 20))
        try session.buyProduct(productIdentifier: Self.monthly)
        expectToday(app)
    }

    /// Restore with nothing bought says so and stays.
    @MainActor
    func testRestoreWithNothingToRestoreSaysSo() {
        let app = launch(fixture: "subscriptionEnded", storeKit: true)
        XCTAssertTrue(app.buttons["subscription.resubscribe"].waitForExistence(timeout: 20))
        app.buttons["subscription.restore"].tap()
        let message = app.staticTexts["subscription.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertEqual(message.label, "No subscription to restore.")
        XCTAssertTrue(element(app, "root.subscriptionEnded").exists)
    }

    // MARK: Helpers

    /// The whole app on `fixture`; under `storeKit`, buying through the
    /// StoreKit test file.
    @MainActor
    private func launch(fixture: String, storeKit: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", fixture] + (storeKit ? ["-storeKit"] : [])
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func expectToday(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20), "Not back on the tabs",
                      file: file, line: line)
        XCTAssertFalse(element(app, "root.subscriptionEnded").exists, file: file, line: line)
        XCTAssertTrue(app.tabBars.firstMatch.buttons.element(boundBy: 0).isSelected, "Not on Today",
                      file: file, line: line)
    }
}
