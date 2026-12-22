// EnvironmentTests.swift
import XCTest
@testable import SharedKit

final class EnvironmentTests: XCTestCase {
    func testDebugBuildUsesStagingWhileItIsOn() {
        XCTAssertEqual(BackendEnvironment.forBuild(debug: true, stagingOn: true), .staging)
        XCTAssertEqual(BackendEnvironment.forBuild(debug: true, stagingOn: false), .production)
    }

    func testReleaseBuildUsesProduction() {
        XCTAssertEqual(BackendEnvironment.forBuild(debug: false, stagingOn: true), .production)
        XCTAssertEqual(BackendEnvironment.forBuild(debug: false, stagingOn: false), .production)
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

    /// `PASTE-…` stands for a value Isaac has yet to create.
    /// `worker/test/config.test.ts` checks `wrangler.toml` for the same.
    func testNoPlaceholderIsLeft() {
        for environment in BackendEnvironment.allCases {
            let app = environment.gitHubApp
            for value in [environment.workerURL.absoluteString, app.slug, app.clientID] {
                XCTAssertFalse(value.contains("PASTE-"), "\(environment): \(value)")
            }
        }
    }
}
