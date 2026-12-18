// KeychainTests.swift
import XCTest
import Security
@testable import SharedKit

/// `KeychainItems`, the one keychain helper. Link keys are stored
/// synchronisable, so iCloud Keychain carries them to the user's other
/// devices; GitHub tokens are stored for this device only; 0.1's token
/// items are only ever deleted.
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

    /// Items these tests make and remove, apart from any Shipped keeps.
    private static let probe = KeychainItems(service: "me.isaacmoore.shipped.tests.probe", accessGroup: nil,
                                             reach: .thisDevice)

    /// Whether this build may use the keychain: a signed one.
    private static let keychainAnswers: Bool = {
        do {
            _ = try probe.names()
            return true
        } catch KeychainError.unexpectedStatus(errSecMissingEntitlement) {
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
        for items in [keys.items, tokens.items, Self.probe, KeychainStore(accessGroup: nil).items] {
            try items.deleteAll()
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

    func testThe01DeleteLooksForEvery01Item() {
        let query = KeychainStore().items.query()
        XCTAssertEqual(query[kSecAttrService as String] as? String, "me.isaacmoore.shipped.github")
        XCTAssertNil(query[kSecAttrAccount as String], "every item of 0.1's service")
        XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, KeychainItems.sharedAccessGroup)
        XCTAssertFalse(isTrue(query[kSecAttrSynchronizable as String]), "0.1 never asked for sync")
    }

    func testAnUnsignedBuildGetsTheKeychainsAnswerAsAnError() throws {
        try XCTSkipIf(Self.keychainAnswers, "A signed build may use the keychain")
        XCTAssertThrowsError(try Self.probe.set(Data("x".utf8), account: "a")) { error in
            XCTAssertEqual(error as? KeychainError, .unexpectedStatus(errSecMissingEntitlement))
        }
    }

    // MARK: Read back from the keychain

    func testAServiceWithNoItemsFindsNothing() throws {
        try useKeychain()
        XCTAssertEqual(try Self.probe.names(), [])
        XCTAssertEqual(try Self.probe.all(), [:])
        XCTAssertNil(try Self.probe.data(account: "a"))
        XCTAssertNil(try Self.probe.storedAttributes(account: "a"))
        XCTAssertNoThrow(try Self.probe.delete(account: "a"), "deleting what isn't there succeeds")
        XCTAssertNoThrow(try Self.probe.deleteAll())
    }

    func testSettingAnItemAgainReplacesIt() throws {
        try useKeychain()
        try Self.probe.set(Data("one".utf8), account: "a")
        try Self.probe.set(Data("two".utf8), account: "a")
        try Self.probe.set(Data("three".utf8), account: "b")

        XCTAssertEqual(try Self.probe.data(account: "a"), Data("two".utf8))
        XCTAssertEqual(try Self.probe.all(), ["a": Data("two".utf8), "b": Data("three".utf8)])
        XCTAssertEqual(Set(try Self.probe.names()), ["a", "b"])

        try Self.probe.delete(account: "a")
        XCTAssertEqual(try Self.probe.names(), ["b"])
    }

    func testThe01DeleteRemovesEveryItemAs01AddedIt() throws {
        try useKeychain()
        // How 0.1's KeychainStore added its token pair: no sync attribute.
        let names = ["github.oauth.token", TokenManager.accessAccount, TokenManager.refreshAccount,
                     TokenManager.expiryAccount, TokenManager.refreshExpiryAccount]
        for name in names {
            let added = SecItemAdd([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: KeychainStore.service,
                kSecAttrAccount as String: name,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
                kSecValueData as String: Data("old".utf8),
            ] as CFDictionary, nil)
            XCTAssertEqual(added, errSecSuccess)
        }
        try Self.probe.set(Data("other".utf8), account: "a")
        let legacy = KeychainStore(accessGroup: nil)
        XCTAssertEqual(Set(try legacy.items.names()), Set(names))

        try legacy.deleteAll()
        try legacy.deleteAll()

        XCTAssertEqual(try legacy.items.names(), [], "every 0.1 item is gone, and a second delete succeeds")
        XCTAssertEqual(try Self.probe.names(), ["a"], "another service's items stay")
    }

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
        XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, KeychainItems.sharedAccessGroup)
        XCTAssertEqual(GitHubTokenStore().items.query()[kSecAttrAccessGroup as String] as? String,
                       KeychainItems.sharedAccessGroup)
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
