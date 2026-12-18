// OnboardingDotPage.swift
// The layout the dot steps share, from the prototype: a heading at the top,
// the dots in the middle, what the step says below them, and its button
// at the bottom. Go ship and the practice draw with it.
import SwiftUI

struct OnboardingDotPage<Heading: View, Footer: View, Action: View>: View {
    let field: DotField
    /// The field's identifier, for UI tests.
    var fieldIdentifier: String?
    @ViewBuilder let heading: Heading
    @ViewBuilder let footer: Footer
    @ViewBuilder let action: Action

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Shortest the field gets, on a short screen or at large text sizes.
    private static var smallestField: CGFloat { 150 }

    /// Go ship has no button.
    private var hasAction: Bool { Action.self != EmptyView.self }

    init(
        field: DotField,
        fieldIdentifier: String? = nil,
        @ViewBuilder heading: () -> Heading,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder action: () -> Action
    ) {
        self.field = field
        self.fieldIdentifier = fieldIdentifier
        self.heading = heading()
        self.footer = footer()
        self.action = action()
    }

    var body: some View {
        // At accessibility sizes the button wraps and grows; pinned, it would
        // cover much of the page, so it ends the scrolling content instead.
        let pinned = hasAction && !typeSize.isAccessibilitySize
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    Spacer(minLength: Spacing.xl)
                    field
                        .frame(maxWidth: .infinity)
                        .frame(height: Self.fieldHeight(for: field.shape, in: proxy.size))
                        .accessibilityIdentifier(fieldIdentifier ?? "")
                    Spacer(minLength: Spacing.xl)
                    footer
                    if hasAction, !pinned {
                        action.padding(.top, Spacing.xl)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.l)
                .padding(.bottom, bottomPadding(pinned: pinned))
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinned {
                action
                    .padding(.horizontal, Spacing.screen)
                    .padding(.top, Spacing.s)
                    .padding(.bottom, Spacing.m)
                    // Content scrolling under the button stays hidden behind it.
                    .background(surface.background)
            }
        }
    }

    private func bottomPadding(pinned: Bool) -> CGFloat {
        if !hasAction { return Spacing.xxl }
        return pinned ? Spacing.xl : Spacing.m
    }

    /// The prototype's size for `shape` on its 390-point phone, smaller when
    /// the screen is narrower or short or the text is large, so what is
    /// under the dots stays in view.
    static func fieldHeight(for shape: DotShape, in size: CGSize) -> CGFloat {
        let full = CGFloat(shape.referenceHeight)
        let byWidth = full * size.width / CGFloat(DotLayouts.referenceWidth)
        let byHeight = size.height * 0.4
        return max(smallestField, min(full, byWidth, byHeight))
    }
}

extension OnboardingDotPage where Action == EmptyView {
    /// A page with no button: what is under the dots ends it.
    init(
        field: DotField,
        fieldIdentifier: String? = nil,
        @ViewBuilder heading: () -> Heading,
        @ViewBuilder footer: () -> Footer
    ) {
        self.init(field: field, fieldIdentifier: fieldIdentifier, heading: heading, footer: footer) { EmptyView() }
    }
}

/// A count under the dots, "2 of 3 commits", and the line under it. Their
/// identifiers are `<identifier>.count` and `<identifier>.line`.
struct OnboardingCount: View {
    /// What the count shows, for its rolling digits.
    let value: Int
    let count: Text
    let line: Text
    let identifier: String

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            count
                .shippedFont(.title)
                .foregroundStyle(surface.primaryText)
                .contentTransition(.numericText(value: Double(value)))
                .shippedAnimation(Motion.pop, value: value)
                .accessibilityIdentifier("\(identifier).count")
            line
                .shippedFont(.lede)
                .foregroundStyle(surface.secondaryText)
                .accessibilityIdentifier("\(identifier).line")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
