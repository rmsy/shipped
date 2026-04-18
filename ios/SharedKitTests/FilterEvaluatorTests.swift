// FilterEvaluatorTests.swift
import XCTest
@testable import SharedKit

final class FilterEvaluatorTests: XCTestCase {
    func testEmptyFilterAllowsEverything() {
        let filter = Filter()
        XCTAssertTrue(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/widget"))
    }

    func testExcludeOrgBlocks() {
        let filter = Filter(excludeOrgs: ["acme"])
        XCTAssertFalse(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/widget"))
        XCTAssertTrue(FilterEvaluator.isAllowed(filter: filter, org: "other", repo: "other/widget"))
    }

    func testIncludeRepoIsAllowList() {
        let filter = Filter(includeRepos: ["acme/widget"])
        XCTAssertTrue(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/widget"))
        XCTAssertFalse(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/other"))
    }

    func testExcludeBeatsInclude() {
        let filter = Filter(includeOrgs: ["acme"], excludeRepos: ["acme/secret"])
        XCTAssertTrue(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/widget"))
        XCTAssertFalse(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/secret"))
    }

    func testCaseInsensitiveMatch() {
        let filter = Filter(excludeOrgs: ["AcMe"])
        XCTAssertFalse(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/widget"))
    }

    func testIncludeOrgOnly() {
        let filter = Filter(includeOrgs: ["acme"])
        XCTAssertTrue(FilterEvaluator.isAllowed(filter: filter, org: "acme", repo: "acme/x"))
        XCTAssertFalse(FilterEvaluator.isAllowed(filter: filter, org: "other", repo: "other/x"))
    }

    func testIncludeOrgOrRepoSatisfiesWhenBothActive() {
        let filter = Filter(includeOrgs: ["acme"], includeRepos: ["other/special"])
        XCTAssertTrue(FilterEvaluator.isAllowed(filter: filter, org: "other", repo: "other/special"))
        XCTAssertFalse(FilterEvaluator.isAllowed(filter: filter, org: "other", repo: "other/plain"))
    }
}
