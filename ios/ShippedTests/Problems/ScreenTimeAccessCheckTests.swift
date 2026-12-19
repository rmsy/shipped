// ScreenTimeAccessCheckTests.swift
import XCTest
@testable import Shipped

/// The settle reads behind saving Screen Time access (#123, #398).
@MainActor
final class ScreenTimeAccessCheckTests: XCTestCase {
    /// iOS's answers, one per read, the last one repeating; and the waits
    /// asked for between them.
    private final class FakeIOS {
        var answers: [Bool]
        private(set) var reads = 0
        private(set) var waits: [Duration] = []
        init(_ answers: [Bool]) { self.answers = answers }

        func read() -> Bool {
            defer { reads += 1 }
            return answers[min(reads, answers.count - 1)]
        }

        func sleep(_ wait: Duration) { waits.append(wait) }
    }

    private func change(saved: Bool?, setupFinished: Bool = true, _ system: FakeIOS) async -> Bool? {
        await ScreenTimeAccessCheck.change(saved: saved, setupFinished: setupFinished,
                                           systemAllows: { system.read() }, sleep: { system.sleep($0) })
    }

    func testAccessThatComesBackSavesAtOnce() async {
        let system = FakeIOS([true])
        let saved = await change(saved: false, system)
        XCTAssertEqual(saved, true)
        XCTAssertEqual(system.reads, 1)
        XCTAssertEqual(system.waits, [])
    }

    func testAccessThatStaysGoneSavesOffAfterEveryRead() async {
        let system = FakeIOS([false])
        let saved = await change(saved: true, system)
        XCTAssertEqual(saved, false)
        XCTAssertEqual(system.reads, 4)
        XCTAssertEqual(system.waits, [.seconds(1), .seconds(2), .seconds(4)])
    }

    func testAccessThatReturnsWhileSettlingSavesNothing() async {
        let system = FakeIOS([false, false, true])
        let saved = await change(saved: true, system)
        XCTAssertNil(saved)
        XCTAssertEqual(system.reads, 3)
        XCTAssertEqual(system.waits, [.seconds(1), .seconds(2)])
    }

    func testACancelledWaitSavesNothing() async {
        struct Cancelled: Error {}
        let saved = await ScreenTimeAccessCheck.change(saved: true, setupFinished: true, systemAllows: { false },
                                                       sleep: { _ in throw Cancelled() })
        XCTAssertNil(saved)
    }

    func testNothingChangesWhenIOSAgreesOrBeforeSetupFinished() async {
        let agrees = await change(saved: true, FakeIOS([true]))
        XCTAssertNil(agrees)
        let notSetUp = FakeIOS([false])
        let early = await change(saved: true, setupFinished: false, notSetUp)
        XCTAssertNil(early)
        XCTAssertEqual(notSetUp.waits, [])
    }
}
