// CardParts.swift
// The parts the cards on Today share, beyond the design system's
// `ShippedCard`.
import SwiftUI
import SharedKit

/// A card's link, underlined, at least 44 points tall, as "Open GitHub
/// email settings" on the Commits not counting board.
struct CardLink<Label: View>: View {
    let destination: URL
    let id: String
    @ViewBuilder let label: Label

    var body: some View {
        Link(destination: destination) {
            label
                .shippedFont(.button)
                .multilineTextAlignment(.leading)
                .underline()
                .foregroundStyle(.textPrimary)
                .frame(minHeight: Size.minimumHitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier(id)
        .padding(.top, Spacing.xxs)
    }
}

/// The row of quiet choices along a card's foot, under a hairline, as on
/// the Commits not counting board. Stacked at accessibility text sizes.
struct CardActions<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.l))
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            layout { content }
                .padding(.top, Spacing.xxs)
        }
        .padding(.top, Spacing.m)
    }
}

/// One of `CardActions`' choices: a quiet text button at least 44 points
/// tall.
struct CardActionButton<Label: View>: View {
    let id: String
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label
                .shippedFont(.footnote)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.textSecondary)
                .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
