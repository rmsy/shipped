// AccessibilityAudit.swift
import XCTest

extension XCTestCase {
    /// Runs Apple's accessibility audit, every type, on what `app` is showing
    /// and fails the test once for each issue, naming its type and element.
    /// An issue an exemption in `AuditExemptions.all` covers for `scene`
    /// doesn't fail.
    ///
    /// The audit sees only what is on screen: content scrolled out of view
    /// isn't audited.
    @MainActor
    func assertAccessible(
        _ app: XCUIApplication,
        scene: String,
        exemptions: [AuditExemption] = AuditExemptions.all,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var attempt = 1
        while true {
            let findings = AuditFindings()
            do {
                try app.performAccessibilityAudit(for: .all) { issue in
                    // Each issue is ours to report or let pass, so XCTest records none.
                    let element = AuditedElement(issue.element)
                    if !exemptions.contains(where: { $0.covers(scene: scene, type: issue.auditType, element: element) }) {
                        findings.list.append("\(issue.auditType.name) on \(element): \(issue.compactDescription)")
                    }
                    return true
                }
            } catch let error as NSError where error.isAuditTimeout && attempt < auditAttempts {
                // The simulator's first audits can time out while its
                // accessibility services start; a later one completes.
                attempt += 1
                continue
            } catch {
                XCTFail("The accessibility audit couldn't run on \(scene): \(error)", file: file, line: line)
                return
            }
            for finding in findings.list {
                XCTFail("Accessibility audit, \(scene): \(finding)", file: file, line: line)
            }
            return
        }
    }
}

/// How many times an audit that times out is tried.
private let auditAttempts = 3

private extension NSError {
    /// "Audit failed to complete in time".
    var isAuditTimeout: Bool {
        domain == "com.apple.xcode.xctest.accessibilityAudit" && code == -56
    }
}

/// What the audit's handler found, collected for reporting after it returns.
private final class AuditFindings {
    var list: [String] = []
}

/// The element an issue is on, by what an exemption can name it by.
struct AuditedElement: CustomStringConvertible {
    let identifier: String
    let label: String

    /// Whether `name` is this element's identifier, or its label when it has
    /// no identifier. An issue on no element is named by the empty string.
    func isNamed(_ name: String) -> Bool {
        identifier.isEmpty ? label == name : identifier == name
    }

    var description: String {
        switch (identifier.isEmpty, label.isEmpty) {
        case (false, true): return "“\(identifier)”"
        case (false, false): return "“\(identifier)” (labelled “\(label)”)"
        case (true, false): return "the element labelled “\(label)”"
        case (true, true): return "an element with no identifier or label"
        }
    }
}

extension AuditedElement {
    init(_ element: XCUIElement?) {
        self.init(identifier: element?.identifier ?? "", label: element?.label ?? "")
    }
}

extension XCUIAccessibilityAuditType {
    /// The audit type's name in the XCTest API, as an exemption spells it.
    var name: String {
        switch self {
        case .contrast: return "contrast"
        case .elementDetection: return "elementDetection"
        case .hitRegion: return "hitRegion"
        case .sufficientElementDescription: return "sufficientElementDescription"
        case .dynamicType: return "dynamicType"
        case .textClipped: return "textClipped"
        case .trait: return "trait"
        case .all: return "all"
        default: return "audit type \(rawValue)"
        }
    }
}
