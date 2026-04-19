// UserPreferences.swift
import Foundation

/// Which palette the app renders in. Reachable from SharedKit so the shield
/// extension can tint itself to match the user's chosen accent.
public enum PaletteKind: String, Codable, Sendable, CaseIterable {
    case green
    case blue
    case sunset
}

/// Appearance override: follow the system, or force light/dark.
public enum AppearanceMode: String, Codable, Sendable, CaseIterable {
    case auto
    case light
    case dark
}

public struct UserPreferences: Codable, Sendable, Equatable {
    public var palette: PaletteKind
    public var appearance: AppearanceMode

    public init(palette: PaletteKind = .green,
                appearance: AppearanceMode = .auto) {
        self.palette = palette
        self.appearance = appearance
    }

    public static let `default` = UserPreferences()
}
