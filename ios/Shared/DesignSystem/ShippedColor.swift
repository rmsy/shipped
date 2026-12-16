// ShippedColor.swift
// The colours of the approved v1 design (December 15, 2026), with a light,
// dark and Increase Contrast value for each. In SharedKit, so the shield,
// the widgets and the app draw from one set.
//
// Values come from the design reference's boards. Where a board's value
// fails 4.5:1 for text, the token says so and what it uses instead; the
// pull request for #87 lists each.
import SwiftUI
import UIKit

/// One colour in four appearances. `uiColor` and `color` follow the trait
/// collection or SwiftUI environment they are drawn in; both are built once,
/// when the token is.
public struct ColorToken: Hashable, @unchecked Sendable {
    public let name: String
    public let light: RGBA
    public let dark: RGBA
    public let lightIncreasedContrast: RGBA
    public let darkIncreasedContrast: RGBA
    /// A dynamic colour: it changes with light and dark and with Increase
    /// Contrast. Use it where UIKit wants a colour (the shield).
    public let uiColor: UIColor
    public let color: Color

    public init(
        _ name: String,
        light: RGBA,
        dark: RGBA,
        lightIncreasedContrast: RGBA? = nil,
        darkIncreasedContrast: RGBA? = nil
    ) {
        self.name = name
        self.light = light
        self.dark = dark
        let lightIncreased = lightIncreasedContrast ?? light
        let darkIncreased = darkIncreasedContrast ?? dark
        self.lightIncreasedContrast = lightIncreased
        self.darkIncreasedContrast = darkIncreased

        let variants = (light.uiColor, dark.uiColor, lightIncreased.uiColor, darkIncreased.uiColor)
        let dynamic = UIColor { traits in
            switch (traits.userInterfaceStyle == .dark, traits.accessibilityContrast == .high) {
            case (false, false): return variants.0
            case (true, false): return variants.1
            case (false, true): return variants.2
            case (true, true): return variants.3
            }
        }
        uiColor = dynamic
        color = Color(uiColor: dynamic)
    }

    // Identity is the name and the four values; the built colours follow
    // from them.
    public static func == (lhs: ColorToken, rhs: ColorToken) -> Bool {
        lhs.name == rhs.name && lhs.light == rhs.light && lhs.dark == rhs.dark
            && lhs.lightIncreasedContrast == rhs.lightIncreasedContrast
            && lhs.darkIncreasedContrast == rhs.darkIncreasedContrast
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(light)
        hasher.combine(dark)
        hasher.combine(lightIncreasedContrast)
        hasher.combine(darkIncreasedContrast)
    }

    public func resolve(dark isDark: Bool, increasedContrast: Bool) -> RGBA {
        switch (isDark, increasedContrast) {
        case (false, false): return light
        case (true, false): return dark
        case (false, true): return lightIncreasedContrast
        case (true, true): return darkIncreasedContrast
        }
    }

}

public extension RGBA {
    var uiColor: UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

/// Every colour the app, the shield and the widgets use. Screens never
/// write a hex value of their own.
public enum ShippedColor {
    /// Brand orange, as a fill: buttons, the Today fill, the widget, the
    /// shield's tile. Type on it is `onBrand`.
    /// Increase Contrast keeps it in light (black type on it is already
    /// 9.6:1, and a darker orange lowers that) and brightens it in dark.
    public static let brand = ColorToken(
        "brand",
        light: RGBA(0xFF9500),
        dark: RGBA(0xFF9500),
        darkIncreasedContrast: RGBA(0xFFB340)
    )

    /// Type and marks on `brand`.
    public static let onBrand = ColorToken(
        "onBrand",
        light: .black,
        dark: .black
    )

    /// Smaller type on `brand` ("2 more commits and your apps unlock.").
    /// The board draws it at 75%; 60% would be 4.3:1.
    public static let onBrandSecondary = ColorToken(
        "onBrandSecondary",
        light: RGBA.black.opacity(0.75),
        dark: RGBA.black.opacity(0.75),
        lightIncreasedContrast: RGBA.black.opacity(0.85),
        darkIncreasedContrast: RGBA.black.opacity(0.85)
    )

    /// Orange used as type or as a mark on the screen's own background: the
    /// streak number on You, "Goal met" on History. #FF9500 is 2.2:1 on
    /// white, so light uses the darker orange of the app icon's dark levels.
    public static let brandText = ColorToken(
        "brandText",
        light: RGBA(0x995900),
        dark: RGBA(0xFF9500),
        lightIncreasedContrast: RGBA(0x7A4700),
        darkIncreasedContrast: RGBA(0xFFB340)
    )

    /// The screen's background.
    public static let canvas = ColorToken(
        "canvas",
        light: .white,
        dark: .black
    )

    /// Cards, empty History cells, the grouped background of a sheet.
    public static let surface = ColorToken(
        "surface",
        light: RGBA(0xF2F2F7),
        dark: RGBA(0x1C1C1E),
        lightIncreasedContrast: RGBA(0xE5E5EA),
        darkIncreasedContrast: RGBA(0x2C2C2E)
    )

    /// The secondary button ("Done" under "Share").
    public static let surfaceRaised = ColorToken(
        "surfaceRaised",
        light: RGBA(0xE5E5EA),
        dark: RGBA(0x3A3A3C),
        lightIncreasedContrast: RGBA(0xD1D1D6),
        darkIncreasedContrast: RGBA(0x48484A)
    )

    public static let textPrimary = ColorToken(
        "textPrimary",
        light: .black,
        dark: .white
    )

    /// Dates, values in a row, captions. The boards use 45% to 75%; 45% of
    /// black on white is 3.4:1, so one value at 60% (5.7:1) stands for them.
    public static let textSecondary = ColorToken(
        "textSecondary",
        light: RGBA.black.opacity(0.6),
        dark: RGBA.white.opacity(0.6),
        lightIncreasedContrast: RGBA.black.opacity(0.75),
        darkIncreasedContrast: RGBA.white.opacity(0.75)
    )

    /// Row separators and the tab bar's top line.
    public static let hairline = ColorToken(
        "hairline",
        light: RGBA.black.opacity(0.12),
        dark: RGBA.white.opacity(0.14),
        lightIncreasedContrast: RGBA.black.opacity(0.3),
        darkIncreasedContrast: RGBA.white.opacity(0.35)
    )

    /// The flame's fire, deep orange to near white, from the onboarding
    /// prototype: the dot field's lit flame (#107) settles each dot on one
    /// step. Fire is light, not type, so it is the same in every
    /// appearance and is left out of `all`'s contrast checks.
    public static let fire: [ColorToken] = ([
        0xFF6500, 0xFF7400, 0xFF8400, 0xFF9500, 0xFFA00A,
        0xFFB321, 0xFFC943, 0xFFDF79, 0xFFF1BD,
    ] as [UInt32]).enumerated().map { step, hex in
        ColorToken("fire\(step)", light: RGBA(hex), dark: RGBA(hex))
    }

    /// The glow under a lit flame, from its core to its edge: 100%, 46%
    /// at 54% of the way out, then nothing. Pair with `fireGlowStops`.
    public static let fireGlow: [ColorToken] = [
        ColorToken("fireGlowCore", light: RGBA(0xFF8A00), dark: RGBA(0xFF8A00)),
        ColorToken("fireGlowMiddle", light: RGBA(0xFF6000, alpha: 0x75 / 255.0), dark: RGBA(0xFF6000, alpha: 0x75 / 255.0)),
        ColorToken("fireGlowEdge", light: RGBA(0xFF5000, alpha: 0), dark: RGBA(0xFF5000, alpha: 0)),
    ]
    /// Where each `fireGlow` colour sits, from the centre (0) to the edge (1).
    public static let fireGlowStops: [Double] = [0, 0.54, 1]

    /// Every token, for the gallery and the contrast tests.
    public static let all: [ColorToken] = [
        brand, onBrand, onBrandSecondary, brandText,
        canvas, surface, surfaceRaised,
        textPrimary, textSecondary, hairline,
    ]
}

/// `.foregroundStyle(.brand)`, `.background(.surface)` and so on. Named so
/// they never shadow SwiftUI's own `.primary`, `.secondary` or `.background`.
public extension ShapeStyle where Self == Color {
    static var brand: Color { ShippedColor.brand.color }
    static var onBrand: Color { ShippedColor.onBrand.color }
    static var onBrandSecondary: Color { ShippedColor.onBrandSecondary.color }
    static var brandText: Color { ShippedColor.brandText.color }
    static var canvas: Color { ShippedColor.canvas.color }
    static var surface: Color { ShippedColor.surface.color }
    static var surfaceRaised: Color { ShippedColor.surfaceRaised.color }
    static var textPrimary: Color { ShippedColor.textPrimary.color }
    static var textSecondary: Color { ShippedColor.textSecondary.color }
    static var hairline: Color { ShippedColor.hairline.color }
}
