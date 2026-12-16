// AuditSelfTests.swift
import XCTest

/// The audit helper catches what it should: a button with no label fails it,
/// and so does an exemption with no issue.
final class AuditSelfTests: XCTestCase {
    @MainActor
    func testTheAuditFailsOnAButtonWithNoLabel() {
        let app = XCUIApplication()
        app.launchArguments = ["-scene", "auditSelfTest"]
        app.launch()
        XCTAssertTrue(app.buttons["audit.unlabelled"].waitForExistence(timeout: 15))

        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { $0.compactDescription.contains("audit.unlabelled") }
        XCTExpectFailure("The unlabelled button fails the audit when nothing exempts it.", options: options) {
            assertAccessible(app, scene: "auditSelfTest", exemptions: [])
        }
        // With its exemption, the same screen passes.
        assertAccessible(app, scene: "auditSelfTest")
    }

    func testAnExemptionWithNoIssueFails() {
        let incomplete = AuditExemption(
            scene: "today", type: .contrast, element: "today.count", reason: "No reason needed here.", issue: nil
        )
        XCTExpectFailure("An exemption with no issue fails.") {
            assertExemptionsAreComplete([incomplete])
        }
    }

    func testEveryExemptionIsComplete() {
        assertExemptionsAreComplete()
    }

    func testAnExemptionCoversOnlyItsSceneTypeAndElement() {
        let exemption = AuditExemption(
            scene: "today", type: .contrast, element: #"today\.count"#, reason: "A reason.", issue: 1
        )
        let count = AuditedElement(identifier: "today.count", label: "3")
        XCTAssertTrue(exemption.covers(scene: "today", type: .contrast, element: count))
        XCTAssertFalse(exemption.covers(scene: "history", type: .contrast, element: count))
        XCTAssertFalse(exemption.covers(scene: "today", type: .textClipped, element: count))
        XCTAssertFalse(exemption.covers(
            scene: "today", type: .contrast, element: AuditedElement(identifier: "today.goal", label: "3")
        ))
        // An element with no identifier is named by its label, matched whole.
        let byLabel = AuditExemption(scene: "today", type: .all, element: #"\d+"#, reason: "A reason.", issue: 1)
        XCTAssertTrue(byLabel.covers(
            scene: "today", type: .hitRegion, element: AuditedElement(identifier: "", label: "42")
        ))
        XCTAssertFalse(byLabel.covers(
            scene: "today", type: .hitRegion, element: AuditedElement(identifier: "", label: "42 commits")
        ))
    }
}
