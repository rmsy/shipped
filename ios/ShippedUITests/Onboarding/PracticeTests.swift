// PracticeTests.swift
import XCTest

/// Onboarding steps 1 to 4, the practice ship, in the whole app on a new
/// install's data: the pick, three practice commits, the unlock, day two
/// and its streak, and Back inside day two.
final class PracticeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testThePracticeFromThePickToTheStreak() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "notSetUp"]
        app.launch()

        // Step 1: Social feeds is picked first; picking Videos moves the check.
        XCTAssertEqual(app.onboardingStep, "distractions")
        let feeds = app.buttons["practice.choice.socialFeeds"]
        let videos = app.buttons["practice.choice.videos"]
        XCTAssertTrue(feeds.isSelected)
        XCTAssertFalse(videos.isSelected)
        videos.tap()
        XCTAssertTrue(videos.isSelected)
        XCTAssertFalse(feeds.isSelected)
        XCTAssertFalse(label(app, "practice.heading").hasPrefix("Practice"))
        app.only("onboarding.continue", .button).tap()

        // Step 2: the pick is locked, and three taps count to three.
        XCTAssertEqual(app.onboardingStep, "practiceLocked")
        expectPractice(app, naming: "Videos")
        XCTAssertEqual(label(app, "practice.count"), "0 of 3 commits")
        XCTAssertEqual(label(app, "practice.line"), "Try shipping three commits.")
        app.only("practice.ship", .button).tap()
        XCTAssertEqual(label(app, "practice.count"), "1 of 3 commits")
        XCTAssertEqual(label(app, "practice.line"), "Two more to unlock them.")
        app.only("practice.ship", .button).tap()
        XCTAssertEqual(label(app, "practice.count"), "2 of 3 commits")
        XCTAssertEqual(label(app, "practice.line"), "One more to unlock them.")
        app.only("practice.ship", .button).tap()

        // Step 3: open.
        XCTAssertEqual(app.onboardingStep, "practiceUnlocked")
        expectPractice(app, naming: "Videos")
        XCTAssertEqual(label(app, "practice.count"), "3 of 3 commits")

        // Back to the lock starts it over.
        app.buttons["onboarding.back"].tap()
        XCTAssertEqual(app.onboardingStep, "practiceLocked")
        XCTAssertEqual(label(app, "practice.count"), "0 of 3 commits")
        for _ in 0..<3 { app.only("practice.ship", .button).tap() }
        XCTAssertEqual(app.onboardingStep, "practiceUnlocked")
        app.only("onboarding.continue", .button).tap()

        // Step 4: day two, one commit to go, then the streak.
        XCTAssertEqual(app.onboardingStep, "practiceDayTwo")
        expectPractice(app)
        XCTAssertEqual(label(app, "practice.count"), "2 of 3 commits")
        app.only("practice.ship", .button).tap()
        XCTAssertEqual(label(app, "practice.streak"), "2-day streak")
        expectPractice(app)

        // Back from the streak returns to day two's lock, not to step 3.
        app.buttons["onboarding.back"].tap()
        XCTAssertEqual(label(app, "practice.count"), "2 of 3 commits")
        XCTAssertEqual(app.onboardingStep, "practiceDayTwo")
        app.only("practice.ship", .button).tap()
        XCTAssertEqual(label(app, "practice.streak"), "2-day streak")

        // On to the real setup; Back from there finds the streak again.
        app.only("onboarding.continue", .button).tap()
        XCTAssertEqual(app.onboardingStep, "connectGitHub")
        app.buttons["onboarding.back"].tap()
        XCTAssertEqual(app.onboardingStep, "practiceDayTwo")
        XCTAssertEqual(label(app, "practice.streak"), "2-day streak")
    }

    // MARK: Helpers

    @MainActor
    private func label(_ app: XCUIApplication, _ identifier: String) -> String {
        app.only(identifier).label
    }

    /// The page says it is practice, to VoiceOver too, and names the pick.
    @MainActor
    private func expectPractice(_ app: XCUIApplication, naming pick: String? = nil,
                                file: StaticString = #filePath, line: UInt = #line) {
        // The heading, "Practice" included, as VoiceOver reads it.
        let read = label(app, "practice.heading")
        XCTAssertTrue(read.hasPrefix("Practice"), read, file: file, line: line)
        if let pick { XCTAssertTrue(read.contains(pick), read, file: file, line: line) }
    }
}

extension XCUIApplication {
    /// The onboarding step on screen, once the one before it has gone.
    @MainActor
    var onboardingStep: String? {
        let prefix = "onboarding.step."
        let markers = descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: markers)
        guard XCTWaiter().wait(for: [one], timeout: 15) == .completed else { return nil }
        return String(markers.firstMatch.identifier.dropFirst(prefix.count))
    }

    /// The one element with `identifier`, once a page on its way out no
    /// longer shows its own.
    @MainActor
    func only(_ identifier: String, _ type: XCUIElement.ElementType = .any,
              file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let query = descendants(matching: type).matching(identifier: identifier)
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: query)
        XCTAssertEqual(XCTWaiter().wait(for: [one], timeout: 5), .completed,
                       "Expected one \(identifier)", file: file, line: line)
        return query.firstMatch
    }

    /// For a walk through the flow that taps Continue on every step: on the
    /// practice's lock, ships its three commits, which finishes the step
    /// (true); on day two's lock, ships the last one, leaving Continue to
    /// the caller (false). Anywhere else does nothing (false).
    @MainActor
    func shipPractice() -> Bool {
        // The step first, once the page before has gone: a quick look for
        // the ship button could still see the page on its way out.
        switch onboardingStep {
        case "practiceLocked":
            for _ in 0..<3 { only("practice.ship", .button).tap() }
            return true
        case "practiceDayTwo" where buttons["practice.ship"].exists:
            only("practice.ship", .button).tap()
            return false
        default:
            return false
        }
    }
}
