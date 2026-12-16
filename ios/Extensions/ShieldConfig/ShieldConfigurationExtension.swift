// ShieldConfigurationExtension.swift
import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit

/// What the shield shows. The progress line went with the 0.1 counting
/// model (#86); #100 writes what the shield says for each lock reason.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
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
        ShieldConfiguration(
            backgroundBlurStyle: .systemMaterial,
            backgroundColor: nil,
            icon: UIImage(systemName: "hammer.fill"),
            title: ShieldConfiguration.Label(text: "Shipped", color: .label),
            subtitle: nil,
            primaryButtonLabel: ShieldConfiguration.Label(text: "Re-check", color: .white),
            primaryButtonBackgroundColor: .systemBlue,
            secondaryButtonLabel: nil
        )
    }
}
