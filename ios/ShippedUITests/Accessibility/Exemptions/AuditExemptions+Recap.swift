// AuditExemptions+Recap.swift
// Recap and After the goal: the accessibility audit issues let pass for now.
// `AuditExemptions.all` lists them.
import XCTest

extension AuditExemptions {
    static let recap: [AuditExemption] = [
        AuditExemption(
            scene: "recap", type: [.contrast, .dynamicType], element: "",
            reason: "The streamed lines, hidden from VoiceOver, caught while they move: faded or clipped at the edges by design.",
            issue: 258
        ),
        AuditExemption(
            scene: "afterTheGoal", type: .dynamicType, element: #"\d+"#,
            reason: "The streak number stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),
    ]
}
