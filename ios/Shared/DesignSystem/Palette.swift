// Hex-string tokens for palettes + themes. SwiftUI wrapper (`Palette`,
// `Theme`) lives in Shipped/DesignSystem and converts these to `Color`s.
import Foundation

public struct PaletteHex: Sendable, Equatable {
    public let scale: [String] // 5 entries, light → dark
    public let accent: String
    public let accentDeep: String

    public init(scale: [String], accent: String, accentDeep: String) {
        precondition(scale.count == 5, "PaletteHex.scale must have 5 entries")
        self.scale = scale
        self.accent = accent
        self.accentDeep = accentDeep
    }
}

/// The three palettes mirrored from `tokens.jsx` in the design prototype.
/// `sunset` is the same as the prototype's `multi` key — renamed for the UI.
public enum PaletteHexLibrary {
    public static let green = PaletteHex(
        scale: ["#ebedf0", "#9be9a8", "#40c463", "#30a14e", "#216e39"],
        accent: "#2ea043",
        accentDeep: "#216e39"
    )

    public static let blue = PaletteHex(
        scale: ["#ebedf0", "#9ec5ff", "#4d94ff", "#0a66ff", "#0a3d91"],
        accent: "#0a66ff",
        accentDeep: "#0a3d91"
    )

    public static let sunset = PaletteHex(
        scale: ["#ebedf0", "#ffd586", "#ff9e4d", "#d9534f", "#7a1f1f"],
        accent: "#d9534f",
        accentDeep: "#7a1f1f"
    )

    public static func forKind(_ kind: PaletteKind) -> PaletteHex {
        switch kind {
        case .green: return green
        case .blue: return blue
        case .sunset: return sunset
        }
    }
}

public struct ThemeHex: Sendable, Equatable {
    public let base: String
    public let card: String
    public let text: String
    public let sec: String
    public let ter: String
    public let sep: String
    public let empty: String

    public init(base: String, card: String, text: String, sec: String, ter: String, sep: String, empty: String) {
        self.base = base
        self.card = card
        self.text = text
        self.sec = sec
        self.ter = ter
        self.sep = sep
        self.empty = empty
    }
}

public enum ThemeHexLibrary {
    public static let light = ThemeHex(
        base: "#F2F2F7",
        card: "#ffffff",
        text: "#000000",
        // Alpha-encoded: last two hex digits are opacity.
        sec: "#3c3c4399",    // rgba(60,60,67,0.6)
        ter: "#3c3c434c",    // rgba(60,60,67,0.3)
        sep: "#3c3c431f",    // rgba(60,60,67,0.12)
        empty: "#ebedf0"
    )

    public static let dark = ThemeHex(
        base: "#0d1117",
        card: "#161b22",
        text: "#f0f6fc",
        sec: "#f0f6fcb3",   // rgba(240,246,252,0.7)
        ter: "#f0f6fc66",   // rgba(240,246,252,0.4)
        sep: "#f0f6fc1a",   // rgba(240,246,252,0.1)
        empty: "#161b22"
    )
}
