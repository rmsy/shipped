// SetupPage.swift
import SwiftUI

/// Steps 9 to 11's page, from their boards: the headline over the step's
/// content, in `OnboardingScaffold`.
struct SetupScaffold<Content: View, Buttons: View>: View {
    let title: Text
    @ViewBuilder let content: (CGSize) -> Content
    @ViewBuilder let buttons: Buttons

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        OnboardingScaffold { size in
            title
                .shippedFont(.headline)
                .foregroundStyle(surface.primaryText)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            content(size)
        } buttons: {
            buttons
        }
    }
}

/// Steps 9 and 10: the headline, the dots in the middle, and a line
/// under them.
struct SetupPage<Buttons: View>: View {
    let title: Text
    let shape: DotShape
    /// What VoiceOver calls the dots. Labelled, they are one image element,
    /// so the audit doesn't take them for text with no element.
    let artLabel: Text
    let info: Text
    @ViewBuilder let buttons: Buttons

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        SetupScaffold(title: title) { size in
            Spacer(minLength: Spacing.l)
            // At accessibility text sizes the words need the room, and the
            // dots, which take a finger, would catch the swipe that scrolls
            // to the line under them.
            if !dynamicTypeSize.isAccessibilitySize {
                DotField(shape: shape, label: artLabel)
                    .foregroundStyle(surface.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: OnboardingDots.height(for: shape, in: size))
                Spacer(minLength: Spacing.l)
            }
            info
                .shippedFont(.lede)
                .foregroundStyle(surface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("setup.info")
        } buttons: {
            buttons
        }
    }
}
