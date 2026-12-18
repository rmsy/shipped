// Buttons.swift
// The boards' buttons: full width, 56 points tall at the default text size,
// corners of 28, a 17-point bold label. They grow with Dynamic Type and wrap
// rather than truncate, between words: a word wider than the button shrinks
// the label rather than break (the `button` style keeps words whole).
import SwiftUI
import SharedKit

enum ShippedButtonKind: CaseIterable {
    /// Orange with black type: the shield's "Close".
    case brand
    /// The strongest button on a plain screen: black on white, white on
    /// black ("Got it", "Add account", "Share").
    case primary
    /// The quieter one beside it: grey ("Done" under "Share").
    case secondary
    /// A button on an orange screen: black with orange type
    /// ("Resubscribe").
    case onBrand

    /// Its label and fill colours. The contrast tests read these too, so
    /// what they check is what is drawn.
    var tokens: (foreground: ColorToken, background: ColorToken) {
        switch self {
        case .brand: return (ShippedColor.onBrand, ShippedColor.brand)
        case .primary: return (ShippedColor.canvas, ShippedColor.textPrimary)
        case .secondary: return (ShippedColor.textPrimary, ShippedColor.surfaceRaised)
        case .onBrand: return (ShippedColor.brand, ShippedColor.onBrand)
        }
    }
}

struct ShippedButtonStyle: ButtonStyle {
    let kind: ShippedButtonKind

    func makeBody(configuration: Configuration) -> some View {
        ShippedButtonBody(kind: kind, label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct ShippedButtonBody<Label: View>: View {
    let kind: ShippedButtonKind
    let label: Label
    let isPressed: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
        label
            .shippedFont(.button)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(kind.tokens.foreground.color)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
            .frame(maxWidth: .infinity, minHeight: Size.buttonHeight)
            .background(kind.tokens.background.color, in: shape)
            .contentShape(shape)
            .opacity(isEnabled ? (isPressed ? 0.75 : 1) : 0.4)
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .shippedAnimation(Motion.press, value: isPressed)
    }
}

extension ButtonStyle where Self == ShippedButtonStyle {
    static var shippedBrand: ShippedButtonStyle { ShippedButtonStyle(kind: .brand) }
    static var shippedPrimary: ShippedButtonStyle { ShippedButtonStyle(kind: .primary) }
    static var shippedSecondary: ShippedButtonStyle { ShippedButtonStyle(kind: .secondary) }
    static var shippedOnBrand: ShippedButtonStyle { ShippedButtonStyle(kind: .onBrand) }
}

/// Two equal buttons, one above the other, as on Share: the first is
/// primary, the second secondary, 10 points apart. Each slot takes any view
/// whose buttons should take that style, such as a `Button` or a
/// `ShareLink`; a slot left empty takes no space.
struct StackedButtons<Primary: View, Secondary: View>: View {
    let primary: Primary
    let secondary: Secondary

    var body: some View {
        VStack(spacing: Spacing.s) {
            primary.buttonStyle(.shippedPrimary)
            secondary.buttonStyle(.shippedSecondary)
        }
    }
}

extension StackedButtons {
    /// The two slots built in place, so a slot can hold a condition.
    init(@ViewBuilder primary: () -> Primary, @ViewBuilder secondary: () -> Secondary) {
        self.init(primary: primary(), secondary: secondary())
    }
}

#if DEBUG
struct ButtonsPreview: View {
    var body: some View {
        VStack(spacing: Spacing.l) {
            Button {} label: { Text(verbatim: "Close") }.buttonStyle(.shippedBrand)
            Button {} label: { Text(verbatim: "Got it") }.buttonStyle(.shippedPrimary)
            StackedButtons {
                Button {} label: { Text(verbatim: "Share") }
            } secondary: {
                Button {} label: { Text(verbatim: "Done") }
            }
            Button {} label: { Text(verbatim: "Resubscribe") }
                .buttonStyle(.shippedOnBrand)
                .padding(Spacing.m)
                .background(.brand)
            Button {} label: { Text(verbatim: "Disabled") }.buttonStyle(.shippedPrimary).disabled(true)
        }
    }
}

#Preview("Light") { DesignSystemPreview(.light) { ButtonsPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { ButtonsPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { ButtonsPreview() } }
#endif
