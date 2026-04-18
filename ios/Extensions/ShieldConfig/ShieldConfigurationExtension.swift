// ShieldConfigurationExtension.swift
import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit
import SharedKit

final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    private let storage = AppGroupStorage()

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding application: Application,
                                in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain,
                                in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }

    private func makeConfiguration() -> ShieldConfiguration {
        let goal = storage.goal
        let progress = storage.dailyProgress
        let title = "Shipped"
        let subtitle = progressLine(goal: goal, progress: progress)

        return ShieldConfiguration(
            backgroundBlurStyle: .systemMaterial,
            backgroundColor: nil,
            icon: UIImage(systemName: "hammer.fill"),
            title: ShieldConfiguration.Label(text: title, color: .label),
            subtitle: ShieldConfiguration.Label(text: subtitle, color: .secondaryLabel),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Re-check", color: .white),
            primaryButtonBackgroundColor: .systemBlue,
            secondaryButtonLabel: nil
        )
    }

    private func progressLine(goal: Goal, progress: DailyProgress) -> String {
        var parts: [String] = []
        if let target = goal.commits {
            parts.append("\(progress.commits)/\(target) commits")
        }
        if let target = goal.prsClosed {
            parts.append("\(progress.prsClosed)/\(target) PRs")
        }
        if let target = goal.issuesClosed {
            parts.append("\(progress.issuesClosed)/\(target) issues")
        }
        if parts.isEmpty { return "Set a goal in Shipped to continue." }
        let combinerText = goal.combiner == .all ? " (all)" : " (any)"
        return parts.joined(separator: " · ") + combinerText
    }
}
