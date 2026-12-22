// UnitTestHost.swift
import SwiftUI

/// The empty app `Main` starts in place of `ShippedApp` to host
/// `ShippedTests`, so nothing of the real app runs beside the tests (see
/// "Hosting unit tests" in this folder's README).
struct UnitTestHost: App {
    var body: some Scene {
        // The tests that render screens put their own window on this scene.
        WindowGroup { Color.clear }
    }

    /// Whether this process hosts unit tests. The app the UI tests drive
    /// doesn't: it launches as it does for a user.
    nonisolated static let isRunning = runs(in: ProcessInfo.processInfo.environment)

    nonisolated static func runs(in environment: [String: String]) -> Bool {
        environment["XCTestConfigurationFilePath"] != nil
    }
}
