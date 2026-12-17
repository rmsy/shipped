// SetupPage.swift
import SwiftUI

/// The frame steps 9 to 11 share, from their boards: the headline at the
/// top, the step's content under it, and its buttons at the bottom. It
/// scrolls when the text is large or the screen short, with the buttons
/// always in view. The content is given the page's size and is at least
/// as tall as it, so spacers in it spread out.
struct SetupScaffold<Content: View, Buttons: View>: View {
    let title: Text
    @ViewBuilder let content: (CGSize) -> Content
    @ViewBuilder let buttons: Buttons

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    title
                        .shippedFont(.headline)
                        .foregroundStyle(surface.primaryText)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                    content(proxy.size)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.l)
                .padding(.bottom, Spacing.xl)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.s) { buttons }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.m)
                // On the page's own colour, so text scrolled under the
                // buttons at large sizes doesn't show around them.
                .background(surface.background)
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

    /// The dots at the prototype's size on its 390-point phone fill their
    /// 300-point box at most this tall.
    private static var artHeight: CGFloat { 300 }
    /// Shortest they get, on a short screen or at large text sizes (below
    /// the accessibility sizes, where they don't show).
    private static var smallestArt: CGFloat { 120 }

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
                    .frame(height: artHeight(in: size))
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

    /// The prototype's size, smaller when the screen is short or the text
    /// is large, so the line under the dots stays in view. As Go ship's
    /// flame (`GoShipScreen.flameHeight`).
    private func artHeight(in size: CGSize) -> CGFloat {
        let byWidth = Self.artHeight * size.width / 390
        let byHeight = size.height * 0.4
        return max(Self.smallestArt, min(Self.artHeight, byWidth, byHeight))
    }
}
