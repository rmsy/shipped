// SetupPage.swift
import SwiftUI

/// The layout steps 9 and 10 share, from their boards: the headline, the
/// dots in the middle, a line under them, and the buttons at the bottom.
/// It scrolls when the text is large or the screen short, with the
/// buttons always in view.
struct SetupPage<Buttons: View>: View {
    let title: Text
    let shape: DotShape
    let info: Text
    @ViewBuilder let buttons: Buttons

    @Environment(\.onboardingSurface) private var surface

    /// The dots at the prototype's size on its 390-point phone fill their
    /// 300-point box at most this tall.
    private static var artHeight: CGFloat { 300 }
    /// Shortest they get, on a short screen or at large text sizes.
    private static var smallestArt: CGFloat { 120 }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    title
                        .shippedFont(.headline)
                        .foregroundStyle(surface.primaryText)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Spacing.l)
                    DotField(shape: shape)
                        .foregroundStyle(surface.primaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: artHeight(in: proxy.size))
                    Spacer(minLength: Spacing.l)
                    info
                        .shippedFont(.lede)
                        .foregroundStyle(surface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("setup.info")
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
        }
    }

    /// The prototype's size, smaller when the screen is short or the text
    /// is large, so the line under the dots stays in view.
    private func artHeight(in size: CGSize) -> CGFloat {
        let byWidth = Self.artHeight * size.width / 390
        let byHeight = size.height * 0.4
        return max(Self.smallestArt, min(Self.artHeight, byWidth, byHeight))
    }
}
