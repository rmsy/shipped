// StubTests.swift
import XCTest
@testable import SharedKit

/// Every stub #86 left throws `NotImplemented` naming the ticket that fills
/// it in. Each ticket deletes its lines here when it replaces its stub.
final class StubTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_350_531)
    private let utc = TimeZone(identifier: "UTC") ?? .current

    private func assertStub(_ ticket: Int, file: StaticString = #filePath, line: UInt = #line,
                            _ call: () async throws -> Void) async {
        do {
            try await call()
            XCTFail("expected NotImplemented(#\(ticket))", file: file, line: line)
        } catch let error as NotImplemented {
            XCTAssertEqual(error.ticket, ticket, file: file, line: line)
            XCTAssertTrue(error.description.contains("#\(ticket)"), file: file, line: line)
        } catch {
            XCTFail("unexpected \(error)", file: file, line: line)
        }
    }

    func testEveryStubNamesItsTicket() async throws {
        let day = try XCTUnwrap(DayKey(rawValue: "2026-12-15"))
        let record = DayRecord(day: day)
        let settings = UserSettings.initial
        let key = try XCTUnwrap(LinkKey(rawValue: String(repeating: "a", count: 43)))
        let client = WorkerClient(baseURL: try XCTUnwrap(URL(string: "https://worker.invalid")))
        let input = LockInput(now: now, timeZone: utc, device: DeviceSetup(deviceID: UUID()),
                              appsReadable: true, settings: settings, today: nil,
                              subscription: nil, passUses: [])

        await assertStub(94) { _ = try SharedStore.open() }
        await assertStub(95) { _ = try DayBoundary.day(containing: self.now, dayEnd: .fourAM, timeZone: self.utc) }
        await assertStub(95) { _ = try DayLedger.adding([], to: record) }
        await assertStub(95) { _ = try DayProgress.counted(record, settings: settings) }
        await assertStub(95) { _ = try DayProgress.isGoalMet(record, settings: settings) }
        await assertStub(96) { _ = try Streaks.current(days: [], today: day) }
        await assertStub(97) { _ = try Stats.baseline(days: [], today: day) }
        await assertStub(98) { _ = try LockDecision.decide(input) }
        await assertStub(98) { try LockEnforcer.run(.appOpen) }
        await assertStub(99) { _ = try PushApplier.apply(userInfo: [:]) }
        await assertStub(99) { try await CatchUp.run() }
        await assertStub(99) { _ = try await client.log(since: nil, linkKeys: [key]) }
        await assertStub(99) {
            try await client.reportState(DeviceStateRequest(deviceId: UUID(), pushMode: .never), linkKeys: [key])
        }
        await assertStub(101) {
            _ = try PassRules.availability(uses: [], now: self.now, dayEnd: .fourAM, timeZone: self.utc)
        }
        await assertStub(102) { _ = try await client.connect(ConnectRequest(githubToken: "t")) }
        await assertStub(102) { _ = try await client.refresh(account: 1, RefreshRequest(githubToken: "t"), linkKey: key) }
        await assertStub(102) { try await client.remove(account: 1, linkKey: key) }
        await assertStub(102) {
            _ = try await client.register(RegisterRequest(deviceId: UUID(), pushToken: "ab",
                                                          environment: .sandbox, linkKeys: [key]))
        }
        await assertStub(102) { try await client.unregister(pushToken: "ab") }
        await assertStub(102) { _ = try LinkKeyStore().key(for: 1) }
        await assertStub(102) { _ = try LinkKeyStore().allKeys() }
        await assertStub(102) { try LinkKeyStore().save(key, for: 1) }
        await assertStub(102) { try LinkKeyStore().delete(for: 1) }
        await assertStub(103) { _ = try await GitHubHistory.repoCatalog(token: "t") }
        await assertStub(105) { _ = try Merge.days(record, record) }
        await assertStub(105) { _ = try Merge.settings(settings, settings) }
    }
}
