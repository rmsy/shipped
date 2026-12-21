// SentryReportTests.swift
import SharedKit
import XCTest
@testable import Shipped

/// What Sentry gets of the errors and store problems the app reports (#414).
/// sentry-cocoa sends all of an error's `userInfo` and description, and
/// those of the errors under it, so each test checks the whole error.
final class SentryReportTests: XCTestCase {

    /// A failed save, as CloudKit reports one, over the request that failed.
    func testCarriesNoFailingURL() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/device/secret-token"))
        let request = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: [
            NSURLErrorFailingURLErrorKey: url,
            NSURLErrorFailingURLStringErrorKey: url.absoluteString,
            NSLocalizedDescriptionKey: "\(url) timed out",
        ])
        let error = NSError(domain: "CKErrorDomain", code: 1, userInfo: [
            NSUnderlyingErrorKey: request,
            NSURLErrorFailingURLErrorKey: url,
            NSDebugDescriptionErrorKey: "GET \(url) failed",
            "ServerErrorDescription": "no answer from \(url)",
        ])
        XCTAssertTrue(everything(in: error).contains("secret-token"))

        let sent = sentryError(error, while: "saving a record to iCloud")

        XCTAssertFalse(everything(in: sent).contains("secret-token"), everything(in: sent))
        XCTAssertEqual(sent.domain, "CKErrorDomain")
        XCTAssertEqual(sent.code, 1)
        XCTAssertEqual(Set(sent.userInfo.keys), [NSDebugDescriptionErrorKey, NSUnderlyingErrorKey])
        XCTAssertEqual(sent.userInfo[NSDebugDescriptionErrorKey] as? String, "saving a record to iCloud")
        let underlying = try XCTUnwrap(sent.userInfo[NSUnderlyingErrorKey] as? NSError)
        XCTAssertEqual(underlying.domain, NSURLErrorDomain)
        XCTAssertEqual(underlying.code, NSURLErrorTimedOut)
        XCTAssertTrue(underlying.userInfo.isEmpty)
    }

    /// A Swift error's own description, which Sentry would show, stays here.
    func testCarriesNoFilePathFromTheStore() {
        let error = SharedStoreError.io("can't create /private/secret-folder")

        let sent = sentryError(error, while: "opening the shared store")

        XCTAssertFalse(everything(in: sent).contains("secret-folder"), everything(in: sent))
        XCTAssertEqual(sent.domain, (error as NSError).domain)
        XCTAssertEqual(sent.code, (error as NSError).code)
    }

    /// Why a settings file couldn't be read names the repo it stopped at.
    func testStoreProblemCarriesNothingFromTheFile() throws {
        let json = """
        {"kind": "corrupt", "file": "synced/settings.json", "setAsideAs": "synced/settings.json.corrupt-1",
         "detail": "typeMismatch at repoSwitches, octocat/secret-repo", "foundAt": 0}
        """
        let problem = try JSONDecoder().decode(StoreProblem.self, from: Data(json.utf8))
        XCTAssertTrue(problem.description.contains("secret-repo"))

        let sent = sentryMessage(problem)

        XCTAssertEqual(sent, "SharedStore: synced/settings.json was unreadable and set aside")
    }

    private func everything(in error: NSError) -> String {
        "\(error) \(error.userInfo)"
    }
}
