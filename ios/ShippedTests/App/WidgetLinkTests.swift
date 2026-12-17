// WidgetLinkTests.swift
import XCTest
import SharedKit
@testable import Shipped

final class WidgetLinkTabTests: XCTestCase {
    func testEachWidgetLinkOpensItsTab() throws {
        XCTAssertEqual(AppTab(link: try XCTUnwrap(WidgetLink.today)), .today)
        XCTAssertEqual(AppTab(link: try XCTUnwrap(WidgetLink.history)), .history)
    }

    func testReadsTheSchemeAndHostOnly() throws {
        XCTAssertEqual(AppTab(link: try XCTUnwrap(URL(string: "SHIPPED://Today"))), .today)
        XCTAssertEqual(AppTab(link: try XCTUnwrap(URL(string: "shipped://history/?from=widget"))), .history)
    }

    func testUnknownLinksOpenNothing() throws {
        for link in ["shipped://you", "shipped://", "https://today", "today", "shipped:today"] {
            XCTAssertNil(AppTab(link: try XCTUnwrap(URL(string: link))), link)
        }
    }
}

@MainActor
final class WidgetLinkOpeningTests: XCTestCase {
    private let today = URL(string: "shipped://today")!
    private let history = URL(string: "shipped://history")!

    func testOpensTodayAtItsRootOverEverythingPresented() {
        let router = Router(tab: .today)
        router.show(.help)
        router.tab = .you
        router.show(.settings)
        router.show(.afterTheGoal)
        router.show(.share(.streak))
        router.show(.help)

        router.open(today, screen: .tabs, problem: nil, subscriptionEnded: false)

        XCTAssertEqual(router.tab, .today)
        XCTAssertTrue(router.layers.isEmpty)
        XCTAssertEqual(router.paths[.today], [])
        // The tab left behind keeps where it was.
        XCTAssertEqual(router.paths[.you], [.settings])
    }

    func testOpensHistoryAtItsRootOverEverythingPresented() {
        let router = Router(tab: .history)
        router.show(.help)
        router.tab = .today
        router.show(.paywall)

        router.open(history, screen: .tabs, problem: nil, subscriptionEnded: false)

        XCTAssertEqual(router.tab, .history)
        XCTAssertTrue(router.layers.isEmpty)
        XCTAssertEqual(router.paths[.history], [])
    }

    func testKeepsTheRecapAndStreakEndedButClosesWhatIsOverThem() {
        for moment in [Route.recap, .streakEnded] {
            let router = Router(tab: .you)
            router.show(moment)
            router.show(.share(.streak))

            router.open(history, screen: .tabs, problem: nil, subscriptionEnded: false)

            XCTAssertEqual(router.tab, .history)
            XCTAssertEqual(router.layers.map(\.route), [moment])
        }
    }

    func testDoesNothingWhileAFlowOrAProblemShows() {
        let cases: [(FirstScreen, Problem?)] = [
            (.onboarding, nil), (.secondDevice, nil),
            (.tabs, .screenTimeOff), (.tabs, .gitHubNotConnected), (.tabs, .reconnectGitHub),
        ]
        for (screen, problem) in cases {
            let router = Router(tab: .you)
            router.show(.recap)

            router.open(today, screen: screen, problem: problem, subscriptionEnded: false)

            XCTAssertEqual(router.tab, .you, "\(screen) \(String(describing: problem))")
            XCTAssertEqual(router.layers.map(\.route), [.recap])
        }
    }

    func testDoesNothingWhileSubscriptionEndedShows() {
        let router = Router(tab: .you)
        router.show(.paywall)

        router.open(today, screen: .tabs, problem: nil, subscriptionEnded: true)

        XCTAssertEqual(router.tab, .you)
        XCTAssertEqual(router.layers.map(\.route), [.paywall])
    }

    func testDoesNothingForALinkItDoesntKnow() {
        let router = Router(tab: .history)
        router.show(.recap)

        router.open(URL(string: "shipped://you")!, screen: .tabs, problem: nil, subscriptionEnded: false)

        XCTAssertEqual(router.tab, .history)
        XCTAssertEqual(router.layers.map(\.route), [.recap])
    }
}
