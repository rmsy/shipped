// PaletteKind.swift
import Foundation

// The 0.1 palettes and appearance override. They moved here from the
// removed `UserPreferences` model (#86) because `Palette` still uses them;
// #87 replaces the 0.1 palettes and deletes this file.

/// Which palette the app renders in.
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
