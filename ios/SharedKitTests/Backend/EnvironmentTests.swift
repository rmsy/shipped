// EnvironmentTests.swift
import XCTest
@testable import SharedKit

final class EnvironmentTests: XCTestCase {
    func testDebugBuildUsesStaging() {
        XCTAssertEqual(BackendEnvironment.forBuild(debug: true), .staging)
    }

    func testReleaseBuildUsesProduction() {
        XCTAssertEqual(BackendEnvironment.forBuild(debug: false), .production)
    }

    /// Tests run in a Debug build.
    func testThisBuildIsItsConfigurations() {
        #if DEBUG
        XCTAssertEqual(BackendEnvironment.current, .staging)
        #else
        XCTAssertEqual(BackendEnvironment.current, .production)
        #endif
    }

    func testProductionIsTheLiveWorkerAndApp() {
        let production = BackendEnvironment.production
        XCTAssertEqual(production.workerURL.absoluteString, "https://shipped.rmsy.workers.dev")
        XCTAssertEqual(production.gitHubApp,
                       GitHubAppIdentity(slug: "shipped-earn-your-scroll", clientID: "Iv23liGtPWzDQTOgokpo"))
    }

    func testStagingHasItsOwnWorkerAndApp() {
        let staging = BackendEnvironment.staging
        let production = BackendEnvironment.production
        XCTAssertEqual(staging.workerURL.absoluteString, "https://shipped-staging.rmsy.workers.dev")
        XCTAssertNotEqual(staging.gitHubApp.slug, production.gitHubApp.slug)
        XCTAssertNotEqual(staging.gitHubApp.clientID, production.gitHubApp.clientID)
    }

    func testWorkerCallsGoUnderTheAddress() {
        for environment in BackendEnvironment.allCases {
            let url = environment.workerURL.appendingPathComponent("device/register")
            XCTAssertEqual(url.host(), environment.workerURL.host(), "\(environment)")
            XCTAssertEqual(url.path(), "/device/register", "\(environment)")
        }
    }
}
