// 0.1 design, kept only because the 0.1 screens in ios/Shipped/Views still
// draw with it. Nothing new may use it. It goes when #88 deletes those
// screens (follow-up: #151).

import SwiftUI
import SharedKit

public struct Palette {
    public let scale: [Color]
    public let accent: Color
    public let accentDeep: Color

    public init(_ hex: PaletteHex) {
        self.scale = hex.scale.map(Color.init(hex:))
        self.accent = Color(hex: hex.accent)
        self.accentDeep = Color(hex: hex.accentDeep)
    }

    public static func forKind(_ kind: PaletteKind) -> Palette {
        Cache.shared.palette(for: kind)
    }

    private final class Cache: @unchecked Sendable {
        static let shared = Cache()
        private var palettes: [PaletteKind: Palette] = [:]
        private let lock = NSLock()

        func palette(for kind: PaletteKind) -> Palette {
            lock.lock(); defer { lock.unlock() }
            if let cached = palettes[kind] { return cached }
            let built = Palette(PaletteHexLibrary.forKind(kind))
            palettes[kind] = built
            return built
        }
    }
}

public struct Theme {
    public let base: Color
    public let card: Color
    public let text: Color
    public let sec: Color
    public let ter: Color
    public let sep: Color
    public let empty: Color

    public init(_ hex: ThemeHex) {
        self.base = Color(hex: hex.base)
        self.card = Color(hex: hex.card)
        self.text = Color(hex: hex.text)
        self.sec = Color(hex: hex.sec)
        self.ter = Color(hex: hex.ter)
        self.sep = Color(hex: hex.sep)
        self.empty = Color(hex: hex.empty)
    }

    public static let light = Theme(ThemeHexLibrary.light)
    public static let dark = Theme(ThemeHexLibrary.dark)

    public static func resolve(colorScheme: ColorScheme, appearance: AppearanceMode) -> Theme {
        switch appearance {
        case .auto:
            return colorScheme == .dark ? .dark : .light
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}

// MARK: - Environment

private struct PaletteKey: EnvironmentKey {
    static let defaultValue: Palette = Palette.forKind(.green)
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: Theme = .light
}

public extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Hex helper

public extension Color {
    /// Parses `#rrggbb` or `#rrggbbaa` hex strings. Invalid input returns
    /// opaque black to make bugs visible in the UI.
    init(hex: String) {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        guard let v = UInt64(s, radix: 16) else {
            self = .black
            return
        }
        let r, g, b, a: Double
        switch s.count {
        case 6:
            r = Double((v >> 16) & 0xff) / 255
            g = Double((v >> 8) & 0xff) / 255
            b = Double(v & 0xff) / 255
            a = 1
        case 8:
            r = Double((v >> 24) & 0xff) / 255
            g = Double((v >> 16) & 0xff) / 255
            b = Double((v >> 8) & 0xff) / 255
            a = Double(v & 0xff) / 255
        default:
            self = .black
            return
        }
        self = Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}
