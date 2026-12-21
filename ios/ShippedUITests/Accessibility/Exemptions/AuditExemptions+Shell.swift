// AuditExemptions+Shell.swift
// The audit's own self-test scene: the accessibility audit issues let pass for now.
// `AuditExemptions.all` lists them.
import XCTest

extension AuditExemptions {
    static let shell: [AuditExemption] = [
        AuditExemption(
            scene: "auditSelfTest", type: .all, element: "audit\\.unlabelled",
            reason: "Broken on purpose, so AuditSelfTests sees the audit fail.",
            issue: 193
        ),
    ]
}
