// Card.swift
// A card as on Today (GitHub having problems, commits that didn't count):
// a rounded block of the surface grey, 20 points inside, corners of 24.
import SwiftUI
import SharedKit

/// Any content on a card.
struct ShippedCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        content
            .padding(Spacing.card)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.surface, in: shape)
            .increasedContrastEdge(shape)
    }
}

/// A card with a title and a line under it.
struct MessageCard: View {
    let title: Text
    let message: Text

    init(_ title: Text, message: Text) {
        self.title = title
        self.message = message
    }

    var body: some View {
        ShippedCard {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                title
                    .shippedFont(.emphasis)
                    .foregroundStyle(.textPrimary)
                message
                    .shippedFont(.message)
                    .foregroundStyle(.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }
}

#if DEBUG
struct CardPreview: View {
    var body: some View {
        MessageCard(
            Text(verbatim: "GitHub is having problems"),
            message: Text(verbatim: "New commits may take a while to show up. They’ll count once GitHub is back.")
        )
    }
}

#Preview("Light") { DesignSystemPreview(.light) { CardPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { CardPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { CardPreview() } }
#endif
