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
    /// A regular expression that matches the whole of the element's
    /// accessibility identifier, or its label when it has no identifier:
    /// `"today\\.count"`, or `"\\d+"` for a number whose label changes
    /// with the fixture. `""` is an element with neither.
    let element: String
    let reason: String
    /// The GitHub issue. An exemption without one fails every audit test.
    let issue: Int?

    func covers(scene: String, type: XCUIAccessibilityAuditType, element: AuditedElement) -> Bool {
        guard self.scene == scene, self.type.contains(type), let pattern = try? Regex(self.element) else {
            return false
        }
        return element.name.wholeMatch(of: pattern) != nil
    }
}

/// Every exemption. Each feature keeps its own in
/// `Exemptions/AuditExemptions+<Feature>.swift`, and a ticket adds or removes
/// one there, never here: add one only with a reason and an issue; remove it
/// with the fix. A feature's first exemption adds its one line to `all`.
enum AuditExemptions {
    /// One line per feature, in alphabetical order.
    static let all: [AuditExemption] = [
        designSystem,
        emergencyPass,
        recap,
        settings,
        shell,
        subscription,
        today,
    ].flatMap { $0 }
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
            if (try? Regex(exemption.element)) == nil {
                XCTFail("\(what) isn't a regular expression.", file: file, line: line)
            }
            if exemption.reason.trimmingCharacters(in: .whitespaces).isEmpty {
                XCTFail("\(what) gives no reason. Every exemption needs one.", file: file, line: line)
            }
        }
    }
}
