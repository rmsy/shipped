// RGBA.swift
// A colour as four sRGB components, and the WCAG 2.x maths the design
// system's contrast tests use. Pure: no UIKit, no environment.
import Foundation

public struct RGBA: Hashable, Sendable {
    /// sRGB components, 0...1.
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `RGBA(0xFF9500)`: a 24-bit `0xRRGGBB` value.
    public init(_ hex: UInt32, alpha: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    public static let black = RGBA(0x000000)
    public static let white = RGBA(0xFFFFFF)

    /// This colour with its alpha replaced.
    public func opacity(_ alpha: Double) -> RGBA {
        RGBA(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// This colour drawn over `background`, as an opaque colour ("source
    /// over" in sRGB, as UIKit and CSS composite).
    public func over(_ background: RGBA) -> RGBA {
        let base = background.alpha < 1 ? background.over(.white) : background
        func blend(_ top: Double, _ bottom: Double) -> Double {
            top * alpha + bottom * (1 - alpha)
        }
        return RGBA(
            red: blend(red, base.red),
            green: blend(green, base.green),
            blue: blend(blue, base.blue)
        )
    }

    /// `fraction` of this colour mixed into `base`, like CSS
    /// `color-mix(in srgb, self N%, base)`. Opaque.
    public func mixed(into base: RGBA, fraction: Double) -> RGBA {
        opacity(fraction).over(base)
    }

    /// WCAG relative luminance of the opaque colour, 0 (black) to 1 (white).
    public var relativeLuminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio of `foreground` drawn over `background`, 1 to 21.
    /// A translucent foreground is composited first.
    public static func contrast(_ foreground: RGBA, on background: RGBA) -> Double {
        let opaqueBackground = background.alpha < 1 ? background.over(.white) : background
        let opaqueForeground = foreground.over(opaqueBackground)
        let first = opaqueForeground.relativeLuminance
        let second = opaqueBackground.relativeLuminance
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
}
