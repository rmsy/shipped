// AuditExemptions+EmergencyPass.swift
// The emergency pass: the accessibility audit issues let pass for now.
// `AuditExemptions.all` lists them.
import XCTest

extension AuditExemptions {
    static let emergencyPass: [AuditExemption] = [
        AuditExemption(
            scene: "emergencyPass", type: .dynamicType, element: "60",
            reason: "The pass's minutes are a numeral, which stops growing at its maximum size, on purpose (#87).",
            issue: 210
        ),
    ]
}
