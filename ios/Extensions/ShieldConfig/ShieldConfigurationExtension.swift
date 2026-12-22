// ShieldConfigurationExtension.swift
import Foundation
import ManagedSettings
import ManagedSettingsUI
import SharedKit
import UIKit

/// Draws the shield over a picked app, category or website: what
/// `ShieldContent` (SharedKit) says for the store as it is now, in the
/// Shield board's colours.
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
        let content = ShieldContent.read()
        // The board is black in light and dark alike, so every colour is
        // the design system's dark one, with Increase Contrast as set.
        let traits = UITraitCollection.current.modifyingTraits { traits in
            traits.userInterfaceStyle = .dark
            traits.accessibilityContrast = UIAccessibility.isDarkerSystemColorsEnabled ? .high : .normal
        }
        func color(_ token: ColorToken) -> UIColor { token.uiColor.resolvedColor(with: traits) }
        return ShieldConfiguration(
            backgroundBlurStyle: .systemMaterialDark,
            backgroundColor: color(ShippedColor.canvas),
            icon: GridMark.shieldIcon(traits: traits),
            title: ShieldConfiguration.Label(text: content.title, color: color(ShippedColor.textPrimary)),
            subtitle: content.subtitle.map {
                ShieldConfiguration.Label(text: $0, color: color(ShippedColor.textSecondary))
            },
            primaryButtonLabel: ShieldConfiguration.Label(text: content.buttonLabel,
                                                          color: color(ShippedColor.onBrand)),
            primaryButtonBackgroundColor: color(ShippedColor.brand),
            secondaryButtonLabel: nil
        )
    }
}
