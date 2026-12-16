// AuditExemptions.swift
import XCTest

/// One accessibility audit issue that is let pass for now. Each names the
/// scene, the audit type, the element, why, and the issue that fixes it or
/// records why it stays.
struct AuditExemption {
    /// The scene's name in `SceneRegistry`.
    let scene: String
    /// The audit type let pass, as `.contrast`. `.all` lets every type pass
    /// on the element.
    let type: XCUIAccessibilityAuditType
    /// The element's accessibility identifier, or its label when it has no
    /// identifier.
    let element: String
    let reason: String
    /// The GitHub issue. An exemption without one fails every audit test.
    let issue: Int?

    func covers(scene: String, type: XCUIAccessibilityAuditType, element: AuditedElement) -> Bool {
        self.scene == scene && self.type.contains(type) && element.isNamed(self.element)
    }
}

/// Every exemption, in one list. Add one only with a reason and an issue;
/// remove it with the fix.
enum AuditExemptions {
    static let all: [AuditExemption] = [
        AuditExemption(
            scene: "auditSelfTest",
            type: .all,
            element: "audit.unlabelled",
            reason: "Broken on purpose, so AuditSelfTests sees the audit fail.",
            issue: 193
        ),
    ]
}

extension XCTestCase {
    /// Fails once for each exemption that names no issue or gives no reason.
    func assertExemptionsAreComplete(
        _ exemptions: [AuditExemption] = AuditExemptions.all,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for exemption in exemptions {
            let what = "The exemption for \(exemption.scene), \(exemption.type.name) on “\(exemption.element)”,"
            if exemption.issue == nil {
                XCTFail("\(what) names no issue. Every exemption needs one.", file: file, line: line)
            }
            if exemption.reason.trimmingCharacters(in: .whitespaces).isEmpty {
                XCTFail("\(what) gives no reason. Every exemption needs one.", file: file, line: line)
            }
        }
    }
}
