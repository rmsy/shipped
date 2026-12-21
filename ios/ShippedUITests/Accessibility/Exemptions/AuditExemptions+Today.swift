// AuditExemptions+Today.swift
// Today: the accessibility audit issues let pass for now.
// `AuditExemptions.all` lists them.
import XCTest

extension AuditExemptions {
    static let today: [AuditExemption] = [
        AuditExemption(
            scene: "today", type: .dynamicType, element: #"\d+"#,
            reason: "The big count stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),
    ]
}
