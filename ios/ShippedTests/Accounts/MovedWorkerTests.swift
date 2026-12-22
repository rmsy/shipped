// MovedWorkerTests.swift
import XCTest
@testable import SharedKit
@testable import Shipped

/// Launching a build that talks to another Worker than the last one on this
/// device: what the app does before anything asks the new Worker.
@MainActor
final class MovedWorkerTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var store: SharedStore!
    private let suite = "MovedWorkerTests"
    private let asOf = Date(timeIntervalSince1970: 1_797_350_531)

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MovedWorkerTests-\(UUID().uuidString)", isDirectory: true)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        store = try SharedStore.open(directory: directory)
        try store.update(.deviceMarkers) { $0.logAsOf = self.asOf }
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        defaults.removePersistentDomain(forName: suite)
        try super.tearDownWithError()
    }

    /// One launch of a build that talks to `worker`, killed before it calls
    /// anything.
    private func launch(_ worker: BackendEnvironment) throws {
        let store = try XCTUnwrap(store)
        PushRegistration(defaults: defaults).startOver(with: worker, open: { store })
    }

    private func keptState() throws -> RegistrationState {
        let data = try XCTUnwrap(defaults.data(forKey: "pushRegistration.state"))
        return try JSONDecoder().decode(RegistrationState.self, from: data)
    }

    func testAnotherWorkerClearsTheLogPositionBeforeTheFirstCatchUp() throws {
        try launch(.production)
        XCTAssertEqual(try store.read(.deviceMarkers).logAsOf, asOf, "production's own position stays")

        try launch(.staging)
        XCTAssertNil(try store.read(.deviceMarkers).logAsOf)
    }

    func testTheSameWorkerClearsNothing() throws {
        try launch(.staging)
        try store.update(.deviceMarkers) { $0.logAsOf = self.asOf }

        try launch(.staging)

        XCTAssertEqual(try store.read(.deviceMarkers).logAsOf, asOf)
    }

    /// The catch-up of a launch killed before registration answered saved
    /// staging's position: going back must still count as a move.
    func testAMoveSurvivesTheAppBeingKilledBeforeRegistrationAnswers() throws {
        try launch(.staging)
        XCTAssertEqual(try keptState().worker, .staging)
        XCTAssertNil(try keptState().registered)
        try store.update(.deviceMarkers) { $0.logAsOf = self.asOf }

        try launch(.production)

        XCTAssertEqual(try keptState().worker, .production)
        XCTAssertNil(try store.read(.deviceMarkers).logAsOf)
    }
}
