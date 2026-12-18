// SentryOptionsTests.swift
import XCTest
@testable import Shipped

/// The options Sentry starts with in the app. Nothing here reaches Sentry:
/// it never starts on a simulator. No `import Sentry`, so the test bundle
/// doesn't link a second copy of it.
final class SentryOptionsTests: XCTestCase {

    /// Sentry's defaults record every request's URL, and ours name push
    /// tokens, accounts and repos (#390).
    func testRecordsNoRequestURL() {
        let options = sentryOptions()

        XCTAssertFalse(options.enableNetworkBreadcrumbs)
        XCTAssertFalse(options.enableNetworkTracking)
        XCTAssertFalse(options.enableCaptureFailedRequests)
        XCTAssertFalse(options.sendDefaultPii)
    }
}
