// 0.1 design, kept only because the 0.1 screens in ios/Shipped/Views still
// draw with it. Nothing new may use it. It goes when #88 deletes those
// screens (follow-up: #151).

import SwiftUI

public enum Tokens {
    public static let cardRadius: CGFloat = 18
    public static let heroRadius: CGFloat = 22
    public static let tabBarRadius: CGFloat = 28
    public static let pillRadius: CGFloat = 999

    public static let largeTitle: Font = .system(size: 34, weight: .heavy)
    public static let title2: Font = .system(size: 28, weight: .bold)
    public static let body: Font = .system(size: 17, weight: .regular)
    public static let bodyMedium: Font = .system(size: 17, weight: .medium)
    public static let bodySemibold: Font = .system(size: 17, weight: .semibold)
    public static let footnote: Font = .system(size: 13, weight: .regular)
    public static let caption: Font = .system(size: 12, weight: .medium)

    public static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    public static let monoCaption: Font = mono(12, weight: .medium)
    public static let monoFootnote: Font = mono(13)
    public static let monoBody: Font = mono(15)
}
