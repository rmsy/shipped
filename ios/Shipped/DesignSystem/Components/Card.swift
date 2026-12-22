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

/// A card with a title and a line under it, which VoiceOver reads as one
/// element.
///
/// With actions, it has a foot under a hairline that holds them (a row, or
/// a column at accessibility text sizes), and can have a link under the
/// line. Its title is then a heading, and each part an element of its own.
/// The link is drawn as `.shippedLink` and each action as `.shippedQuiet`,
/// unless a button sets its own style.
struct MessageCard<LinkContent: View, Actions: View>: View {
    private let title: Text
    private let message: Text
    private let link: LinkContent
    private let actions: Actions
    /// Set on a card with actions, and only there.
    private let id: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// A card with actions. `id` is its accessibility identifier, and
    /// `<id>.title` its title's.
    init(
        id: String,
        _ title: Text,
        message: Text,
        @ViewBuilder link: () -> LinkContent = { EmptyView() },
        @ViewBuilder actions: () -> Actions
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.link = link()
        self.actions = actions()
    }

    var body: some View {
        if let id {
            ShippedCard {
                VStack(alignment: .leading, spacing: 0) {
                    titleText
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("\(id).title")
                    messageText
                    link
                        .buttonStyle(.shippedLink)
                        .padding(.top, Spacing.xxs)
                    foot
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(id)
        } else {
            ShippedCard {
                VStack(alignment: .leading, spacing: 0) {
                    titleText
                    messageText
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var titleText: some View {
        title
            .shippedFont(.emphasis)
            .foregroundStyle(.textPrimary)
    }

    private var messageText: some View {
        message
            .shippedFont(.message)
            .foregroundStyle(.textSecondary)
            .padding(.top, Spacing.xs)
    }

    @ViewBuilder private var foot: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.l))
        Hairline()
            .padding(.top, Spacing.m)
        layout { actions }
            .buttonStyle(.shippedQuiet)
            .padding(.top, Spacing.xxs)
    }
}

extension MessageCard where LinkContent == EmptyView, Actions == EmptyView {
    init(_ title: Text, message: Text) {
        id = nil
        self.title = title
        self.message = message
        link = EmptyView()
        actions = EmptyView()
    }
}

#if DEBUG
struct CardPreview: View {
    var body: some View {
        VStack(spacing: Spacing.m) {
            MessageCard(
                Text(verbatim: "GitHub is having problems"),
                message: Text(verbatim: "New commits may take a while to show up. They’ll count once GitHub is back.")
            )
            MessageCard(
                id: "preview.actions",
                Text(verbatim: "2 commits didn’t count"),
                message: Text(verbatim: "They were made with an email that isn’t on your GitHub account.")
            ) {
                Button {} label: { Text(verbatim: "Open GitHub email settings") }
            } actions: {
                Button {} label: { Text(verbatim: "Not my email") }
                Button {} label: { Text(verbatim: "Don’t show again") }
            }
        }
    }
}

#Preview("Light") { DesignSystemPreview(.light) { CardPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { CardPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { CardPreview() } }
#endif
