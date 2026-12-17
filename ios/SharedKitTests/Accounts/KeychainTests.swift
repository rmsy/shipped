// KeychainTests.swift
import XCTest
import Security
@testable import SharedKit

/// Link keys are stored synchronisable, so iCloud Keychain carries them to
/// the user's other devices; GitHub tokens are stored for this device only.
///
/// The attributes each item is written with are checked everywhere. The
/// keychain itself answers only a signed build: CI's is unsigned and gets
/// `errSecMissingEntitlement`, so there the tests that read items back
/// from the keychain are skipped, and only for that answer. They use no
/// access group, which a test build can't hold.
final class KeychainTests: XCTestCase {
    private let account: GitHubUserID = 406_387
    private var keys: LinkKeyStore!
    private var tokens: GitHubTokenStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        keys = LinkKeyStore(accessGroup: nil)
        tokens = GitHubTokenStore(accessGroup: nil)
    }

    override func tearDownWithError() throws {
        if Self.keychainAnswers { try clear() }
        try super.tearDownWithError()
    }

    /// Whether this build may use the keychain: a signed one.
    private static let keychainAnswers: Bool = {
        let probe = KeychainItems(service: "me.isaacmoore.shipped.tests.probe", accessGroup: nil, reach: .thisDevice)
        do {
            _ = try probe.names()
            return true
        } catch KeychainStore.KeychainError.unexpectedStatus(errSecMissingEntitlement) {
            return false
        } catch {
            return true
        }
    }()

    /// Starts a test that reads the real keychain back, from empty.
    private func useKeychain() throws {
        try XCTSkipUnless(Self.keychainAnswers, "The keychain needs a signed build (errSecMissingEntitlement)")
        try clear()
    }

    private func clear() throws {
        for items in [keys.items, tokens.items] {
            for name in try items.all().keys { try items.delete(account: name) }
        }
    }

    private func key(_ letter: Character) throws -> LinkKey {
        try XCTUnwrap(LinkKey(rawValue: String(repeating: letter, count: 43)))
    }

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

    // MARK: Read back from the keychain

    func testALinkKeyIsSynchronisableAndReadableAfterFirstUnlock() throws {
        try useKeychain()
        try keys.save(key("a"), for: account)

        let attributes = try XCTUnwrap(keys.items.storedAttributes(account: String(account)))
        XCTAssertTrue(isTrue(attributes[kSecAttrSynchronizable as String]))
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlock as String)
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, LinkKeyStore.service)
    }

    func testAGitHubTokenStaysOnThisDevice() throws {
        try useKeychain()
        try tokens.storage(for: account).setString("ghu_secret", account: TokenManager.accessAccount)

        let item = AccountTokenStorage.item(account, TokenManager.accessAccount)
        let attributes = try XCTUnwrap(tokens.items.storedAttributes(account: item))
        XCTAssertFalse(isTrue(attributes[kSecAttrSynchronizable as String]))
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String,
                       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    func testTheSharedAccessGroupIsUsedOutsideTests() {
        let query = LinkKeyStore().items.query(account: "1")
        XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, KeychainStore.defaultAccessGroup)
        XCTAssertEqual(GitHubTokenStore().items.query()[kSecAttrAccessGroup as String] as? String,
                       KeychainStore.defaultAccessGroup)
    }

    func testLinkKeysRoundTrip() throws {
        try useKeychain()
        try keys.save(key("a"), for: 1)
        try keys.save(key("b"), for: 2)
        try keys.save(key("c"), for: 2)

        XCTAssertEqual(try keys.key(for: 2), try key("c"))
        XCTAssertEqual(try keys.allKeys(), [1: try key("a"), 2: try key("c")])

        try keys.delete(for: 1)
        XCTAssertNil(try keys.key(for: 1))
        XCTAssertEqual(try keys.allKeys().count, 1)
    }

    func testTokensAreKeptPerAccount() async throws {
        try useKeychain()
        let tokens = try XCTUnwrap(tokens)
        let expires = Date(timeIntervalSince1970: 1_900_000_000)
        try await TokenManager(storage: tokens.storage(for: 1), workerBaseURL: XCTUnwrap(URL(string: "https://w.invalid")))
            .store(Tokens(accessToken: "one", refreshToken: "r1", accessExpiresAt: expires, refreshExpiresAt: nil))
        try tokens.storage(for: 2).setString("two", account: TokenManager.refreshAccount)

        XCTAssertEqual(try tokens.accounts(), [1], "only an account with an access token holds one")
        XCTAssertEqual(try tokens.storage(for: 1).getString(account: TokenManager.accessAccount), "one")

        try tokens.delete(for: 1)
        XCTAssertEqual(try tokens.accounts(), [])
        XCTAssertNil(try tokens.storage(for: 1).getString(account: TokenManager.refreshAccount))
    }
}
