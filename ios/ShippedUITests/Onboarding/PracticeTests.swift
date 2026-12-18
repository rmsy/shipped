// PracticeTests.swift
import XCTest

/// Onboarding steps 1 to 4, the practice ship, in the whole app on a new
/// install's data: the pick, three practice commits, the unlock, day two
/// and its streak, and Back inside day two. Each tap is on the page of the
/// step on screen, once the page before has gone.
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
        var page = app.onboardingPage("distractions")
        let feeds = page.buttons["practice.choice.socialFeeds"]
        let videos = page.buttons["practice.choice.videos"]
        XCTAssertTrue(feeds.isSelected)
        XCTAssertFalse(videos.isSelected)
        videos.tap()
        XCTAssertTrue(videos.isSelected)
        XCTAssertFalse(feeds.isSelected)
        XCTAssertFalse(label(page, "practice.heading").hasPrefix("Practice"))
        OnboardingWalk.tapContinue(on: page)

        // Step 2: the pick is locked, and three taps count to three.
        page = app.onboardingPage("practiceLocked")
        expectPractice(page, naming: "Videos")
        XCTAssertEqual(label(page, "practice.count"), "0 of 3 commits")
        XCTAssertEqual(label(page, "practice.line"), "Try shipping three commits.")
        page.only("practice.ship", .button).tap()
        XCTAssertEqual(label(page, "practice.count"), "1 of 3 commits")
        XCTAssertEqual(label(page, "practice.line"), "Two more to unlock them.")
        page.only("practice.ship", .button).tap()
        XCTAssertEqual(label(page, "practice.count"), "2 of 3 commits")
        XCTAssertEqual(label(page, "practice.line"), "One more to unlock them.")
        page.only("practice.ship", .button).tap()

        // Step 3: open.
        page = app.onboardingPage("practiceUnlocked")
        expectPractice(page, naming: "Videos")
        XCTAssertEqual(label(page, "practice.count"), "3 of 3 commits")

        // Back to the lock starts it over.
        app.buttons["onboarding.back"].tap()
        page = app.onboardingPage("practiceLocked")
        XCTAssertEqual(label(page, "practice.count"), "0 of 3 commits")
        for _ in 0..<3 { page.only("practice.ship", .button).tap() }
        page = app.onboardingPage("practiceUnlocked")
        OnboardingWalk.tapContinue(on: page)

        // Step 4: day two, one commit to go, then the streak.
        page = app.onboardingPage("practiceDayTwo")
        expectPractice(page)
        XCTAssertEqual(label(page, "practice.count"), "2 of 3 commits")
        page.only("practice.ship", .button).tap()
        XCTAssertEqual(label(page, "practice.streak"), "2-day streak")
        expectPractice(page)

        // Back from the streak returns to day two's lock, not to step 3.
        app.buttons["onboarding.back"].tap()
        page = app.onboardingPage("practiceDayTwo")
        XCTAssertEqual(label(page, "practice.count"), "2 of 3 commits")
        page.only("practice.ship", .button).tap()
        XCTAssertEqual(label(page, "practice.streak"), "2-day streak")

        // On to the real setup; Back from there finds the streak again.
        OnboardingWalk.tapContinue(on: page)
        _ = app.onboardingPage("connectGitHub")
        app.buttons["onboarding.back"].tap()
        page = app.onboardingPage("practiceDayTwo")
        XCTAssertEqual(label(page, "practice.streak"), "2-day streak")
    }

    // MARK: Helpers

    @MainActor
    private func label(_ page: XCUIElement, _ identifier: String) -> String {
        page.only(identifier).label
    }

    /// The page says it is practice, to VoiceOver too, and names the pick.
    @MainActor
    private func expectPractice(_ page: XCUIElement, naming pick: String? = nil,
                                file: StaticString = #filePath, line: UInt = #line) {
        // The heading, "Practice" included, as VoiceOver reads it.
        let read = label(page, "practice.heading")
        XCTAssertTrue(read.hasPrefix("Practice"), read, file: file, line: line)
        if let pick { XCTAssertTrue(read.contains(pick), read, file: file, line: line) }
    }
}
