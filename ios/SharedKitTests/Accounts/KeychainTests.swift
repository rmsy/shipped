// KeychainTests.swift
import XCTest
import Security
@testable import SharedKit

/// `KeychainItems`, the one keychain helper. Link keys are stored
/// synchronisable, so iCloud Keychain carries them to the user's other
/// devices; GitHub tokens are stored for this device only; 0.1's token
/// items are only ever deleted.
///
/// These check the attributes each item is written with. The keychain
/// refuses this bundle, which runs outside the app and so has no
/// entitlements, however it is signed. The tests that read items back are
/// `KeychainReadBackTests`, in ShippedTests, which runs inside the app.
final class KeychainTests: XCTestCase {
    private let account: GitHubUserID = 406_387
    private let keys = LinkKeyStore(environment: .production, accessGroup: nil)
    private let tokens = GitHubTokenStore(environment: .production, accessGroup: nil)

    private func isTrue(_ value: Any?) -> Bool {
        (value as? Bool) == true || (value as? NSNumber)?.boolValue == true
    }

    // MARK: What each item is written with

    func testALinkKeyIsWrittenSynchronisableAndReadableAfterFirstUnlock() {
        let attributes = keys.items.addAttributes(account: String(account))
        XCTAssertTrue(isTrue(attributes[kSecAttrSynchronizable as String]))
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlock as String)
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, LinkKeyStore.service)
        XCTAssertTrue(isTrue(keys.items.query()[kSecAttrSynchronizable as String]),
                      "a synced item is found only by a query that asks for one")
    }

    func testAGitHubTokenIsWrittenForThisDeviceOnly() {
        let attributes = tokens.items.addAttributes(account: AccountTokenStorage.item(account, TokenManager.accessAccount))
        XCTAssertFalse(isTrue(attributes[kSecAttrSynchronizable as String]))
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String,
                       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, GitHubTokenStore.service)
    }

    /// Production's names are on users' devices: changing one would lose
    /// their keys and tokens.
    func testStagingsItemsAreKeptApartFromProductions() {
        XCTAssertEqual(LinkKeyStore(environment: .production).items.service, "me.isaacmoore.shipped.link-keys")
        XCTAssertEqual(LinkKeyStore(environment: .staging).items.service, "me.isaacmoore.shipped.link-keys.staging")
        XCTAssertEqual(GitHubTokenStore(environment: .production).items.service, "me.isaacmoore.shipped.github-tokens")
        XCTAssertEqual(GitHubTokenStore(environment: .staging).items.service,
                       "me.isaacmoore.shipped.github-tokens.staging")
    }

    func testABuildUsesItsOwnEnvironmentsItems() {
        XCTAssertEqual(LinkKeyStore().items.service,
                       LinkKeyStore(environment: .current).items.service)
        XCTAssertEqual(GitHubTokenStore().items.service,
                       GitHubTokenStore(environment: .current).items.service)
    }

    func testThe01DeleteLooksForEvery01Item() {
        let query = KeychainStore().items.query()
        XCTAssertEqual(query[kSecAttrService as String] as? String, "me.isaacmoore.shipped.github")
        XCTAssertNil(query[kSecAttrAccount as String], "every item of 0.1's service")
        XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, KeychainItems.sharedAccessGroup)
        XCTAssertFalse(isTrue(query[kSecAttrSynchronizable as String]), "0.1 never asked for sync")
    }

    func testTheSharedAccessGroupIsUsedOutsideTests() {
        let query = LinkKeyStore().items.query(account: "1")
        XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, KeychainItems.sharedAccessGroup)
        XCTAssertEqual(GitHubTokenStore().items.query()[kSecAttrAccessGroup as String] as? String,
                       KeychainItems.sharedAccessGroup)
    }

    func testTheKeychainsRefusalIsAnError() {
        let probe = KeychainItems(service: "me.isaacmoore.shipped.tests.probe", accessGroup: nil, reach: .thisDevice)
        XCTAssertThrowsError(try probe.set(Data("x".utf8), account: "a")) { error in
            XCTAssertEqual(error as? KeychainError, .unexpectedStatus(errSecMissingEntitlement))
        }
    }
}
