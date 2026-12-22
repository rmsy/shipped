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

/// Every exemption, in one list. Add one only with a reason and an issue;
/// remove it with the fix.
enum AuditExemptions {
    static let all: [AuditExemption] = [
        AuditExemption(
            scene: "auditSelfTest", type: .all, element: "audit\\.unlabelled",
            reason: "Broken on purpose, so AuditSelfTests sees the audit fail.",
            issue: 193
        ),

        // Today
        AuditExemption(
            scene: "today", type: .dynamicType, element: #"\d+"#,
            reason: "The big count stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),
        AuditExemption(
            scene: "today", type: .contrast, element: #"Shipped keeps working.*"#,
            reason: "At the largest size the payment card's line runs below the fold, under the debug controls, "
                + "which the audit measures it against. Its colours pass ColorTests (textSecondary on surface).",
            issue: 321
        ),
        AuditExemption(
            scene: "today", type: .contrast, element: #"You pushed them, .*"#,
            reason: "At the largest size the didn't-count card runs below the fold, under the debug controls, "
                + "which the audit measures it against. It passes in the cards scene.",
            issue: 321
        ),

        // Recap
        AuditExemption(
            scene: "recap", type: [.contrast, .dynamicType], element: "",
            reason: "The streamed lines, hidden from VoiceOver, caught while they move: faded or clipped at the edges by design.",
            issue: 258
        ),

        // After the goal
        AuditExemption(
            scene: "afterTheGoal", type: .dynamicType, element: #"\d+"#,
            reason: "The streak number stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),

        // Settings
        AuditExemption(
            scene: "settingsGoal", type: .dynamicType, element: #"\d+"#,
            reason: "The big goal number stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),
        AuditExemption(
            scene: "settingsDayEnd", type: .dynamicType, element: #"\d{1,2}[:.]\d{2}.*"#,
            reason: "The big chosen time stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),
        AuditExemption(
            scene: "settingsLockedApps", type: .sufficientElementDescription, element: "",
            reason: "Inside Apple's FamilyActivityPicker, which the app can't label. Ours are all labelled.",
            issue: 295
        ),

        // Emergency pass
        AuditExemption(
            scene: "emergencyPass", type: .dynamicType, element: "60",
            reason: "The pass's minutes are a numeral, which stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),

        // Onboarding
        AuditExemption(
            scene: "onboardingPromise", type: .contrast, element: #"(onboarding\.continue)?"#,
            reason: "\"I promise\" is disabled until the promise is signed, and a disabled button is dimmed. "
                + "It passes in the onboardingPromiseSigned scene. The audit sometimes reports this one finding "
                + "without its element.",
            issue: 617
        ),

        // Design system gallery
        AuditExemption(
            scene: "designSystem", type: .dynamicType, element: "30",
            reason: "The gallery's numeral samples stop growing at their maximum size, on purpose (#87).",
            issue: 210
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
            if (try? Regex(exemption.element)) == nil {
                XCTFail("\(what) isn't a regular expression.", file: file, line: line)
            }
            if exemption.reason.trimmingCharacters(in: .whitespaces).isEmpty {
                XCTFail("\(what) gives no reason. Every exemption needs one.", file: file, line: line)
            }
        }
    }
}
