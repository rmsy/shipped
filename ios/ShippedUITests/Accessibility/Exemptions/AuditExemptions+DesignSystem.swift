// AuditExemptions+DesignSystem.swift
// The design system gallery: the accessibility audit issues let pass for now.
// `AuditExemptions.all` lists them.
import XCTest

extension AuditExemptions {
    static let designSystem: [AuditExemption] = [
        AuditExemption(
            scene: "designSystem", type: .dynamicType, element: "30",
            reason: "The gallery's numeral samples stop growing at their maximum size, on purpose (#87).",
            issue: 210
        ),
    ]
}
