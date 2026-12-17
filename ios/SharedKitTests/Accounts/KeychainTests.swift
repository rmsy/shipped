// KeychainTests.swift
import XCTest
import Security
@testable import SharedKit

/// Link keys are stored synchronisable, so iCloud Keychain carries them to
/// the user's other devices; GitHub tokens are stored for this device only.
/// Read back from the keychain itself. The tests run unsigned, so without
/// the shared access group.
final class KeychainTests: XCTestCase {
    private let account: GitHubUserID = 406_387
    private var keys: LinkKeyStore!
    private var tokens: GitHubTokenStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        keys = LinkKeyStore(accessGroup: nil)
        tokens = GitHubTokenStore(accessGroup: nil)
        try clear()
    }

    override func tearDownWithError() throws {
        try clear()
        try super.tearDownWithError()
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

    func testALinkKeyIsSynchronisableAndReadableAfterFirstUnlock() throws {
        try keys.save(key("a"), for: account)

        let attributes = try XCTUnwrap(keys.items.storedAttributes(account: String(account)))
        XCTAssertTrue(isTrue(attributes[kSecAttrSynchronizable as String]))
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlock as String)
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, LinkKeyStore.service)
    }

    func testAGitHubTokenStaysOnThisDevice() throws {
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
