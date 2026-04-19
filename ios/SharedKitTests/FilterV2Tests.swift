// FilterV2Tests.swift
import XCTest
@testable import SharedKit

final class FilterV2Tests: XCTestCase {
    // MARK: - JSON round-trip

    func testJSONRoundTripPreservesRepos() throws {
        let original = FilterV2(
            defaultScope: .none,
            repos: [
                RepoRule(name: "foo/bar", state: .count),
                RepoRule(name: "foo/baz", state: .ignore),
            ]
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(FilterV2.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    // MARK: - Legacy translation

    func testAllScopeTreatsIgnoresAsExcludes() {
        let v2 = FilterV2(
            defaultScope: .all,
            repos: [
                RepoRule(name: "owner/a", state: .count),
                RepoRule(name: "owner/b", state: .ignore),
            ]
        )
        let legacy = v2.toLegacy()
        XCTAssertTrue(legacy.includeRepos.isEmpty,
                      ".all scope produces an empty includeRepos set (allow-all)")
        XCTAssertEqual(legacy.excludeRepos, ["owner/b"])
    }

    func testNoneScopeProducesAllowlist() {
        let v2 = FilterV2(
            defaultScope: .none,
            repos: [
                RepoRule(name: "owner/a", state: .count),
                RepoRule(name: "owner/b", state: .count),
                RepoRule(name: "owner/c", state: .ignore),
            ]
        )
        let legacy = v2.toLegacy()
        XCTAssertEqual(legacy.includeRepos, ["owner/a", "owner/b"])
        XCTAssertEqual(legacy.excludeRepos, ["owner/c"])
    }

    func testPublicOnlyScopeMirrorsAllInLegacyShape() {
        // Filter can't express public-vs-private; documented lossy behavior.
        let v2 = FilterV2(
            defaultScope: .publicOnly,
            repos: [RepoRule(name: "x/y", state: .ignore)]
        )
        let legacy = v2.toLegacy()
        XCTAssertTrue(legacy.includeRepos.isEmpty)
        XCTAssertEqual(legacy.excludeRepos, ["x/y"])
    }

    func testFromLegacyEmptyIncludesMapsToAll() {
        let legacy = Filter(includeRepos: [], excludeRepos: ["ignore/this"])
        let v2 = FilterV2.fromLegacy(legacy)
        XCTAssertEqual(v2.defaultScope, .all)
        XCTAssertEqual(
            Set(v2.repos),
            [RepoRule(name: "ignore/this", state: .ignore)]
        )
    }

    func testFromLegacyWithIncludesMapsToNoneScope() {
        let legacy = Filter(includeRepos: ["a/b"], excludeRepos: ["c/d"])
        let v2 = FilterV2.fromLegacy(legacy)
        XCTAssertEqual(v2.defaultScope, .none)
        XCTAssertEqual(
            Set(v2.repos),
            [
                RepoRule(name: "a/b", state: .count),
                RepoRule(name: "c/d", state: .ignore),
            ]
        )
    }

    // MARK: - Round-trip across mapping layer

    func testRoundTripThroughLegacyPreservesIntent() {
        // Start in v2 shape; go to legacy, back to v2 — semantics must match.
        let v2 = FilterV2(
            defaultScope: .none,
            repos: [
                RepoRule(name: "one/two", state: .count),
                RepoRule(name: "three/four", state: .ignore),
            ]
        )
        let roundTripped = FilterV2.fromLegacy(v2.toLegacy())
        XCTAssertEqual(roundTripped.defaultScope, .none)
        XCTAssertEqual(Set(roundTripped.repos), Set(v2.repos))
    }

    // MARK: - Storage

    func testAppGroupStorageFilterV2FallsBackToLegacyWhenUnset() {
        let defaults = UserDefaults(suiteName: "FilterV2Tests")!
        defaults.removePersistentDomain(forName: "FilterV2Tests")
        let storage = AppGroupStorage(defaults: defaults)

        // Seed the legacy filter without writing filterV2.
        storage.filter = Filter(includeRepos: ["legacy/repo"], excludeRepos: [])
        let v2 = storage.filterV2
        XCTAssertEqual(v2.defaultScope, .none)
        XCTAssertEqual(Set(v2.repos), [RepoRule(name: "legacy/repo", state: .count)])

        // Writing filterV2 is authoritative on subsequent reads.
        let newV2 = FilterV2(
            defaultScope: .publicOnly,
            repos: [RepoRule(name: "new/repo", state: .ignore)]
        )
        storage.filterV2 = newV2
        XCTAssertEqual(storage.filterV2, newV2)
    }
}

// MARK: - Hashable helper for set comparison in tests

extension RepoRule: Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(state)
    }
}
