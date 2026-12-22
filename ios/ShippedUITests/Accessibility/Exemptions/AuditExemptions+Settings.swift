// AuditExemptions+Settings.swift
// Settings and its pages: the accessibility audit issues let pass for now.
// `AuditExemptions.all` lists them.
import XCTest

extension AuditExemptions {
    static let settings: [AuditExemption] = [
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
    ]
}
