// ShellTests.swift
import XCTest
@testable import Shipped

final class LaunchOptionsTests: XCTestCase {
    func testParsesEachMode() {
        XCTAssertEqual(LaunchOptions.parse(["Shipped"]), .normal)
        XCTAssertEqual(LaunchOptions.parse(["Shipped", "-scene", "today"]), .scene(name: "today", fixture: nil))
        XCTAssertEqual(
            LaunchOptions.parse(["Shipped", "-scene", "today", "-fixture", "goalMet"]),
            .scene(name: "today", fixture: "goalMet")
        )
        XCTAssertEqual(LaunchOptions.parse(["Shipped", "-fixture", "secondDevice"]), .fixture("secondDevice"))
        XCTAssertEqual(LaunchOptions.parse(["Shipped", "-scenes"]), .sceneList)
    }

    func testAFlagWithNoValueIsIgnored() {
        XCTAssertEqual(LaunchOptions.parse(["Shipped", "-scene"]), .normal)
        XCTAssertEqual(LaunchOptions.parse(["Shipped", "-scene", "-fixture", "goalMet"]), .fixture("goalMet"))
    }

    func testReadsEveryRemoteFlag() {
        XCTAssertEqual(remoteFlags("-scene", "today"), [:])
        XCTAssertEqual(remoteFlags("-remoteFlag", "github_outage", "true", "-scene", "today"), ["github_outage": "true"])
        XCTAssertEqual(
            remoteFlags("-remoteFlag", "github_outage", "true", "-fixture", "goalMet", "-remoteFlag", "message", ""),
            ["github_outage": "true", "message": ""]
        )
        XCTAssertEqual(remoteFlags("-remoteFlag", "message", "a", "-remoteFlag", "message", "b"), ["message": "b"])
    }

    func testARemoteFlagWithNoValueIsIgnored() {
        XCTAssertEqual(remoteFlags("-remoteFlag"), [:])
        XCTAssertEqual(remoteFlags("-remoteFlag", "message"), [:])
        XCTAssertEqual(remoteFlags("-remoteFlag", "message", "-scene", "today"), [:])
        XCTAssertEqual(remoteFlags("-remoteFlag", "message", "-remoteFlag", "github_outage", "true"),
                       ["github_outage": "true"])
    }

    func testAReleaseBuildIgnoresRemoteFlags() {
        let arguments = ["Shipped", "-scene", "today", "-remoteFlag", "github_outage", "true"]
        XCTAssertEqual(LaunchOptions.remoteFlags(from: arguments, debug: false), [:])
    }

    private func remoteFlags(_ arguments: String...) -> [String: String] {
        LaunchOptions.remoteFlags(from: ["Shipped"] + arguments, debug: true)
    }
}

@MainActor
final class RouterTests: XCTestCase {
    func testEachRoutePresentsItsWay() {
        let router = Router()
        router.show(.settings)
        XCTAssertEqual(router.paths[.today], [.settings])
        router.show(.recap)
        router.show(.share(.streak))
        XCTAssertEqual(router.layers.map(\.route), [.recap, .share(.streak)])
        XCTAssertEqual(router.presented(at: 0, as: .fullScreen).wrappedValue, .recap)
        XCTAssertNil(router.presented(at: 0, as: .sheet).wrappedValue)
        XCTAssertEqual(router.presented(at: 1, as: .sheet).wrappedValue, .share(.streak))
    }

    func testAPushGoesOntoWhatIsOnTop() {
        let router = Router(tab: .you)
        router.show(.share(.streak))
        router.show(.help)
        XCTAssertEqual(router.layers.last?.path, [.help])
        XCTAssertNil(router.paths[.you])
    }

    func testDismissClosesTheTopFirst() {
        let router = Router(tab: .you)
        router.show(.settings)
        router.show(.share(.streak))
        router.show(.help)
        router.dismiss()
        XCTAssertEqual(router.layers.map(\.path), [[]])
        router.dismiss()
        XCTAssertTrue(router.layers.isEmpty)
        router.dismiss()
        XCTAssertEqual(router.paths[.you], [])
    }

    func testClosingALayerClosesEverythingOverIt() {
        let router = Router()
        router.show(.recap)
        router.show(.share(.streak))
        router.presented(at: 0, as: .fullScreen).wrappedValue = nil
        XCTAssertTrue(router.layers.isEmpty)
    }
}

@MainActor
final class RemoteFlagsTests: XCTestCase {
    private let flag = RemoteFlag(key: "flag", fallback: false)
    private let number = RemoteFlag(key: "number", fallback: 3)
    private let text = RemoteFlag(key: "text", fallback: "fallback")

    func testReadsTypedValues() {
        let flags = RemoteFlags.fixed(["flag": "true", "number": "8", "text": "hello"])
        XCTAssertTrue(flags[flag])
        XCTAssertEqual(flags[number], 8)
        XCTAssertEqual(flags[text], "hello")
    }

    func testMissingOrMalformedValuesFallBack() {
        XCTAssertFalse(RemoteFlags.fixed()[flag])
        XCTAssertEqual(RemoteFlags.fixed()[text], "fallback")
        let flags = RemoteFlags.fixed(["flag": "yes", "number": "eight"])
        XCTAssertFalse(flags[flag])
        XCTAssertEqual(flags[number], 3)
    }

    func testFixedFlagsNeverFetch() async {
        let flags = RemoteFlags.fixed(["flag": "true"])
        await flags.refresh()
        XCTAssertEqual(flags.values, ["flag": "true"])
    }
}

final class AnalyticsEventTests: XCTestCase {
    func testTabShownNamesTheTab() {
        let event = AnalyticsEvent.tabShown(.history)
        XCTAssertEqual(event.name, "tab_shown")
        XCTAssertEqual(event.parameters, ["tab": .name("history")])
    }
}
