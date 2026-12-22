// LinkedAccountsTests.swift
import XCTest
@testable import SharedKit

/// How connecting and removing change the linked accounts in the settings.
final class LinkedAccountsTests: XCTestCase {
    private let phone = UUID()
    private let ipad = UUID()

    func testANewAccountIsLinkedNowByThisDevice() throws {
        var settings = UserSettings.initial
        let now = try Counting.time("2026-12-17T09:00:00Z")

        let entry = LinkedAccounts.connected(WireAccount(id: 1, login: "octo", state: .active), by: phone,
                                             at: now, in: &settings)

        XCTAssertEqual(settings.accounts, [entry])
        XCTAssertEqual(entry.login, "octo")
        XCTAssertEqual(entry.state, .active)
        XCTAssertEqual(entry.linkedAt, now)
        XCTAssertEqual(entry.changedAt, now)
        XCTAssertEqual(entry.connectedBy, phone)
        XCTAssertNil(entry.removedAt)
    }

    func testConnectingALinkedAccountAgainKeepsWhoLinkedItAndWhen() throws {
        var linked = try Counting.account(1, state: .needsReconnect)
        linked.connectedBy = ipad
        var settings = try Counting.settings(accounts: [linked])
        let now = try Counting.time("2026-12-17T09:00:00Z")

        let entry = LinkedAccounts.connected(WireAccount(id: 1, login: "renamed", state: .active), by: phone,
                                             at: now, in: &settings)

        XCTAssertEqual(entry.linkedAt, linked.linkedAt)
        XCTAssertEqual(entry.connectedBy, ipad)
        XCTAssertEqual(entry.state, .active, "GitHub just vouched for it")
        XCTAssertEqual(entry.login, "renamed")
        XCTAssertEqual(entry.changedAt, now)
        XCTAssertEqual(settings.accounts.count, 1)
    }

    func testConnectingAnUnchangedAccountLeavesItsEntryAlone() throws {
        let linked = try Counting.account(1)
        var settings = try Counting.settings(accounts: [linked])

        LinkedAccounts.connected(WireAccount(id: 1, login: linked.login, state: .active), by: phone,
                                 at: try Counting.time("2026-12-17T09:00:00Z"), in: &settings)

        XCTAssertEqual(settings.accounts, [linked])
    }

    func testARemovedAccountConnectedAgainIsLinkedAfterItsRemoval() throws {
        let removedAt = try Counting.time("2026-12-10T00:00:00Z")
        var settings = try Counting.settings(accounts: [Counting.account(1, removedAt: removedAt)])
        let now = try Counting.time("2026-12-17T09:00:00Z")

        let entry = LinkedAccounts.connected(WireAccount(id: 1, login: "user1", state: .active), by: phone,
                                             at: now, in: &settings)

        XCTAssertNil(entry.removedAt)
        XCTAssertEqual(entry.linkedAt, now, "later than the removal, so the merge keeps it linked")
        XCTAssertEqual(entry.connectedBy, phone)
        XCTAssertEqual(LinkedAccounts.entry(1, in: settings)?.id, 1)
    }

    func testRemovingKeepsTheEntryMarkedRemoved() throws {
        var settings = try Counting.settings(accounts: [Counting.account(1), Counting.account(2)])
        let now = try Counting.time("2026-12-17T09:00:00Z")

        XCTAssertTrue(LinkedAccounts.removed(1, at: now, in: &settings))

        XCTAssertEqual(settings.accounts.count, 2)
        XCTAssertEqual(settings.accounts[0].removedAt, now)
        XCTAssertEqual(settings.accounts[0].changedAt, now)
        XCTAssertEqual(LinkedAccounts.linked(settings).map(\.id), [2])
        XCTAssertFalse(LinkedAccounts.removed(1, at: now, in: &settings), "already removed")
        XCTAssertFalse(LinkedAccounts.removed(3, at: now, in: &settings), "never linked")
    }

    func testRemovedAtIsTheRemovalOfAnAccountNotLinkedAgain() throws {
        var settings = UserSettings.initial
        let linked = try Counting.time("2026-12-17T09:00:00Z"), removed = try Counting.time("2026-12-17T10:00:00Z")
        LinkedAccounts.connected(WireAccount(id: 1, login: "octo", state: .active), by: phone, at: linked,
                                 in: &settings)
        XCTAssertNil(LinkedAccounts.removedAt(1, in: settings), "linked")
        XCTAssertNil(LinkedAccounts.removedAt(2, in: settings), "never linked")

        LinkedAccounts.removed(1, at: removed, in: &settings)
        XCTAssertEqual(LinkedAccounts.removedAt(1, in: settings), removed)

        LinkedAccounts.connected(WireAccount(id: 1, login: "octo", state: .active), by: ipad,
                                 at: try Counting.time("2026-12-17T11:00:00Z"), in: &settings)
        XCTAssertNil(LinkedAccounts.removedAt(1, in: settings), "linked again")
    }
}
