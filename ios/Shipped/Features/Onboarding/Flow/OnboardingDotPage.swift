// OnboardingDotPage.swift
// The onboarding steps' frame, and the dot steps' layout in it.
import SwiftUI

/// The onboarding page's frame: its content in a column at least as tall
/// as the page, so spacers in it spread out, scrolling when the text is
/// large or the screen short. The buttons stay pinned at the bottom, on
/// the page's colour, except at accessibility text sizes, where they wrap
/// and grow and would cover much of the page, so they end the content
/// instead. The content is given the page's size.
struct OnboardingScaffold<Content: View, Buttons: View>: View {
    @ViewBuilder let content: (CGSize) -> Content
    @ViewBuilder let buttons: Buttons

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A page with no buttons ends with its content.
    private var hasButtons: Bool { Buttons.self != EmptyView.self }

    var body: some View {
        let pinned = hasButtons && !typeSize.isAccessibilitySize
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content(proxy.size)
                    if hasButtons, !pinned {
                        buttonColumn.padding(.top, Spacing.xl)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.l)
                .padding(.bottom, bottomPadding(pinned: pinned))
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                .fadesUnderStatusBar(inset: proxy.safeAreaInsets.top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinned {
                buttonColumn
                    .padding(.horizontal, Spacing.screen)
                    .padding(.top, Spacing.s)
                    .padding(.bottom, Spacing.m)
                    // Content scrolling under the buttons stays hidden behind them.
                    .background(surface.background)
            }
        }
    }

    private var buttonColumn: some View {
        VStack(spacing: Spacing.s) { buttons }
    }

    private func bottomPadding(pinned: Bool) -> CGFloat {
        if !hasButtons { return Spacing.xxl }
        return pinned ? Spacing.xl : Spacing.m
    }
}

/// From the prototype: a heading at the top, the dots in the middle, what
/// the step says below them, and its button at the bottom.
struct OnboardingDotPage<Heading: View, Footer: View, Action: View>: View {
    let field: DotField
    /// The field's identifier, for UI tests.
    var fieldIdentifier: String?
    @ViewBuilder let heading: Heading
    @ViewBuilder let footer: Footer
    @ViewBuilder let action: Action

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
        OnboardingScaffold { size in
            heading
            Spacer(minLength: Spacing.xl)
            field
                .frame(maxWidth: .infinity)
                .frame(height: OnboardingDots.height(for: field.shape, in: size))
                .accessibilityIdentifier(fieldIdentifier ?? "")
            Spacer(minLength: Spacing.xl)
            footer
        } buttons: {
            action
        }
    }
}

/// How tall an onboarding step draws its dots.
enum OnboardingDots {
    /// Shortest the field gets, on a short screen or at large text sizes.
    private static let smallestHeight: CGFloat = 150

    /// The prototype's size for `shape` on its 390-point phone, smaller when
    /// the screen is narrower or short or the text is large, so what is
    /// under the dots stays in view. Every onboarding page with dots in the
    /// middle sizes them with this.
    static func height(for shape: DotShape, in size: CGSize) -> CGFloat {
        let full = CGFloat(shape.referenceHeight)
        let byWidth = full * size.width / CGFloat(DotLayouts.referenceWidth)
        let byHeight = size.height * 0.4
        return max(smallestHeight, min(full, byWidth, byHeight))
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
