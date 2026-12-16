// DesignSystemGallery.swift
// Every token and shared part on one scrolling page, for checking them on a
// device in light, dark, Increase Contrast and any text size. The scene
// launcher (#88) registers it; it is debug-only, so its fixture text is
// not localised.
import SwiftUI
import SharedKit

#if DEBUG
struct DesignSystemGallery: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                section("Colours") { colours }
                section("Type") { typeScale }
                // Each part's own preview content, so the gallery and the
                // previews never drift apart.
                section("Buttons") { ButtonsPreview() }
                section("Lists") { ListsPreview() }
                section("Card") { CardPreview() }
                section("Big count and fill") { BigCountPreview() }
                section("Streak") { StreakCountPreview() }
                section("History cells") { HistoryCellPreview() }
                section("Commit-grid mark") { GridMarkPreview() }
            }
            .padding(Spacing.screen)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.canvas)
        .foregroundStyle(.textPrimary)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(verbatim: title)
                .shippedFont(.eyebrow)
                .foregroundStyle(.textSecondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var colours: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ForEach(ShippedColor.all, id: \.name) { token in
                HStack(spacing: Spacing.m) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(token.color)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(.hairline, lineWidth: 1)
                        }
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                    Text(verbatim: token.name)
                        .shippedFont(.rowLabel)
                }
            }
        }
    }

    private var typeScale: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ForEach(ShippedTextStyle.all, id: \.name) { style in
                // Numeral styles show a number; the rest show their name.
                Text(verbatim: style.size >= 70 ? "30" : style.name)
                    .shippedFont(style)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
            }
        }
    }
}

#Preview("Light") { DesignSystemGallery() }
#Preview("Dark") { DesignSystemGallery().environment(\.colorScheme, .dark) }
#Preview("Largest text") { DesignSystemGallery().environment(\.dynamicTypeSize, .accessibility5) }
#endif
