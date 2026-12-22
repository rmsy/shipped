// KeychainReadBackTests.swift
import XCTest
import Security
@testable import SharedKit

/// Reads items back from the real keychain: link keys, GitHub tokens, and
/// the delete of 0.1's items. `KeychainTests`, in SharedKitTests, checks
/// what each item is written with.
///
/// The keychain answers only an app with entitlements, so these run inside
/// Shipped and need a signed build; the `test` lane signs one ad hoc. In an
/// unsigned build they fail with `errSecMissingEntitlement` rather than
/// skip, so that they can't quietly stop running.
final class KeychainReadBackTests: XCTestCase {
    private let account: GitHubUserID = 406_387
    private let keys = LinkKeyStore(environment: .production, accessGroup: nil)
    private let tokens = GitHubTokenStore(environment: .production, accessGroup: nil)
    private let otherKeys = LinkKeyStore(environment: .staging, accessGroup: nil)
    private let otherTokens = GitHubTokenStore(environment: .staging, accessGroup: nil)
    /// Items these tests make and remove, apart from any Shipped keeps.
    private let probe = KeychainItems(service: "me.isaacmoore.shipped.tests.probe", accessGroup: nil,
                                      reach: .thisDevice)

    /// Each test starts from an empty keychain and leaves it empty. That
    /// deletes the app's own keys and tokens too, and a deleted link key goes
    /// from the user's other devices, so never on a real device.
    override func setUpWithError() throws {
        try super.setUpWithError()
        #if targetEnvironment(simulator)
        try clear()
        #else
        throw XCTSkip("Would delete this device's link keys and GitHub tokens")
        #endif
    }

    override func tearDownWithError() throws {
        #if targetEnvironment(simulator)
        try clear()
        #endif
        try super.tearDownWithError()
    }

    private func clear() throws {
        for items in [keys.items, tokens.items, otherKeys.items, otherTokens.items, probe, KeychainStore(accessGroup: nil).items] {
            try items.deleteAll()
        }
    }

    private func key(_ letter: Character) throws -> LinkKey {
        try XCTUnwrap(LinkKey(rawValue: String(repeating: letter, count: 43)))
    }

    func testAServiceWithNoItemsFindsNothing() throws {
        XCTAssertEqual(try probe.names(), [])
        XCTAssertEqual(try probe.all(), [:])
        XCTAssertNil(try probe.data(account: "a"))
        XCTAssertNil(try probe.storedAttributes(account: "a"))
        XCTAssertNoThrow(try probe.delete(account: "a"), "deleting what isn't there succeeds")
        XCTAssertNoThrow(try probe.deleteAll())
    }

    func testSettingAnItemAgainReplacesIt() throws {
        try probe.set(Data("one".utf8), account: "a")
        try probe.set(Data("two".utf8), account: "a")
        try probe.set(Data("three".utf8), account: "b")

        XCTAssertEqual(try probe.data(account: "a"), Data("two".utf8))
        XCTAssertEqual(try probe.all(), ["a": Data("two".utf8), "b": Data("three".utf8)])
        XCTAssertEqual(Set(try probe.names()), ["a", "b"])

        try probe.delete(account: "a")
        XCTAssertEqual(try probe.names(), ["b"])
    }

    func testThe01DeleteRemovesEveryItemAs01AddedIt() throws {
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
        try probe.set(Data("other".utf8), account: "a")
        let legacy = KeychainStore(accessGroup: nil)
        XCTAssertEqual(Set(try legacy.items.names()), Set(names))

        try legacy.deleteAll()
        try legacy.deleteAll()

        XCTAssertEqual(try legacy.items.names(), [], "every 0.1 item is gone, and a second delete succeeds")
        XCTAssertEqual(try probe.names(), ["a"], "another service's items stay")
    }

    func testALinkKeyIsSynchronisableAndReadableAfterFirstUnlock() throws {
        try keys.save(key("a"), for: account)

        let attributes = try XCTUnwrap(keys.items.storedAttributes(account: String(account)))
        XCTAssertEqual(attributes[kSecAttrSynchronizable as String] as? Bool, true)
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlock as String)
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, LinkKeyStore.service)
    }

    func testAGitHubTokenStaysOnThisDevice() throws {
        try tokens.storage(for: account).setString("ghu_secret", account: TokenManager.accessAccount)

        let item = AccountTokenStorage.item(account, TokenManager.accessAccount)
        let attributes = try XCTUnwrap(tokens.items.storedAttributes(account: item))
        XCTAssertNotEqual(attributes[kSecAttrSynchronizable as String] as? Bool, true)
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String,
                       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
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

    /// One account, connected in a Debug build and in a TestFlight one.
    func testStagingNeverReadsReplacesOrDeletesProductionsItems() throws {
        try keys.save(key("a"), for: account)
        try tokens.storage(for: account).setString("production", account: TokenManager.accessAccount)
        XCTAssertEqual(try otherKeys.allKeys(), [:])
        XCTAssertEqual(try otherTokens.accounts(), [])

        try otherKeys.save(key("b"), for: account)
        try otherTokens.storage(for: account).setString("staging", account: TokenManager.accessAccount)
        XCTAssertEqual(try otherKeys.key(for: account), try key("b"))
        XCTAssertEqual(try keys.key(for: account), try key("a"))

        try otherKeys.delete(for: account)
        try otherTokens.delete(for: account)
        XCTAssertEqual(try keys.allKeys(), [account: try key("a")])
        XCTAssertEqual(try tokens.storage(for: account).getString(account: TokenManager.accessAccount), "production")
    }

    func testTokensAreKeptPerAccount() async throws {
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
