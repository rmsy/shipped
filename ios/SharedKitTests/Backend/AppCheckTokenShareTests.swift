// AppCheckTokenShareTests.swift
import XCTest
import Security
@testable import SharedKit

/// The App Check token the app lends to the shield's button, over storage
/// in memory. The keychain refuses this bundle (see `KeychainTests`), so
/// only the attributes of the real item are checked here.
final class AppCheckTokenShareTests: XCTestCase {
    /// Stands in for the keychain item.
    private final class Storage: @unchecked Sendable {
        struct Refused: Error {}
        var data: Data?
        var writes = 0
        var refuses = false

        var share: AppCheckTokenShare {
            AppCheckTokenShare(read: { self.data }, write: { data in
                if self.refuses { throw Refused() }
                self.data = data
                self.writes += 1
            })
        }
    }

    private let storage = Storage()
    private let now = Date(timeIntervalSince1970: 1_797_350_531)
    private var inAnHour: Date { now.addingTimeInterval(3600) }

    func testASavedTokenIsReadBackWhileItLasts() {
        storage.share.save("token-1", expiresAt: inAnHour)
        // Another process, as the shield's extension is.
        XCTAssertEqual(storage.share.current(at: now), SharedAppCheckToken(token: "token-1", expiresAt: inAnHour))
        XCTAssertEqual(storage.share.current(at: inAnHour.addingTimeInterval(-31))?.token, "token-1")
    }

    func testAnExpiredOrNearlyExpiredTokenIsNotGivenOut() {
        storage.share.save("token-1", expiresAt: inAnHour)
        XCTAssertNil(storage.share.current(at: inAnHour.addingTimeInterval(-30)))
        XCTAssertNil(storage.share.current(at: inAnHour.addingTimeInterval(1)))
    }

    func testNothingSavedOrSomethingElseSavedGivesNoToken() {
        XCTAssertNil(storage.share.current(at: now))
        storage.data = Data("not a token".utf8)
        XCTAssertNil(storage.share.current(at: now))
    }

    func testTheSameTokenIsWrittenOnce() {
        let share = storage.share
        share.save("token-1", expiresAt: inAnHour)
        share.save("token-1", expiresAt: inAnHour)
        XCTAssertEqual(storage.writes, 1)

        share.save("token-2", expiresAt: inAnHour.addingTimeInterval(3600))
        XCTAssertEqual(storage.writes, 2)
        XCTAssertEqual(share.current(at: now)?.token, "token-2")
    }

    func testAFailedSaveIsTriedAgain() {
        let share = storage.share
        storage.refuses = true
        share.save("token-1", expiresAt: inAnHour)
        XCTAssertNil(share.current(at: now))

        storage.refuses = false
        share.save("token-1", expiresAt: inAnHour)
        XCTAssertEqual(share.current(at: now)?.token, "token-1")
    }

    // MARK: The Worker client

    func testThereIsNoClientWithoutATokenThatLasts() {
        XCTAssertNil(storage.share.workerClient(at: now))
        storage.share.save("token-1", expiresAt: inAnHour)
        XCTAssertNil(storage.share.workerClient(at: inAnHour))
    }

    func testTheClientSendsTheSavedToken() async throws {
        storage.share.save("token-1", expiresAt: inAnHour)
        let url = try XCTUnwrap(URL(string: "https://worker.example"))
        let client = try XCTUnwrap(storage.share.workerClient(baseURL: url, at: now))
        XCTAssertEqual(client.baseURL, url)

        var request = URLRequest(url: url)
        await client.authorizer?(&request)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Firebase-AppCheck"), "token-1")
    }

    // MARK: The keychain item

    func testTheTokenIsKeptOnThisDeviceOnlyInTheSharedGroup() {
        let attributes = AppCheckTokenShare.items(accessGroup: KeychainItems.sharedAccessGroup)
            .addAttributes(account: AppCheckTokenShare.account)
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, "me.isaacmoore.shipped.app-check")
        XCTAssertEqual(attributes[kSecAttrAccessGroup as String] as? String, KeychainItems.sharedAccessGroup)
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String,
                       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        let synced = attributes[kSecAttrSynchronizable as String]
        XCTAssertFalse((synced as? Bool) == true || (synced as? NSNumber)?.boolValue == true)
    }
}
