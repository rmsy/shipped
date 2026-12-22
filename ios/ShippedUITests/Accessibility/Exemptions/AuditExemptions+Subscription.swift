// AuditExemptions+Subscription.swift
// The payment card, on Today: the accessibility audit issues let pass for now.
// `AuditExemptions.all` lists them.
import XCTest

extension AuditExemptions {
    static let subscription: [AuditExemption] = [
        AuditExemption(
            scene: "today", type: .contrast, element: #"Shipped keeps working.*"#,
            reason: "At the largest size the payment card's line runs below the fold, under the debug controls, "
                + "which the audit measures it against. Its colours pass ColorTests (textSecondary on surface).",
            issue: 321
        ),
    ]
}
