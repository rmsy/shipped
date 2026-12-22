// GoalNumber.swift
// The goal, drawn as large as the board draws it: far past the type scale's
// largest number, so its outline is taken from the design system's
// `display` style and drawn at any size without blurring.
import CoreText
import SwiftUI
import SharedKit
import UIKit

/// A number's outline in the `display` style's font, its ink centred on
/// the origin.
struct NumberOutline {
    let path: Path
    /// The ink's width.
    let width: CGFloat
    /// A digit's height in the font.
    let height: CGFloat

    init(_ number: Int, locale: Locale) {
        let font = ShippedTextStyle.display.uiFont(at: .large)
        let text = NSAttributedString(string: number.formatted(.number.locale(locale)), attributes: [
            .font: font,
            .kern: ShippedTextStyle.display.tracking(at: font.pointSize),
        ])
        let outline = CGMutablePath()
        let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as? [CTRun] ?? []
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                let place = CGAffineTransform(translationX: position.x, y: position.y)
                if let shape = CTFontCreatePathForGlyph(font as CTFont, glyph, nil) {
                    outline.addPath(shape, transform: place)
                }
            }
        }
        let ink = outline.isEmpty ? .zero : outline.boundingBoxOfPath
        // Font outlines have y pointing up.
        path = Path(outline).applying(
            CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: -ink.midX, y: -ink.midY))
        width = ink.width
        height = font.capHeight
    }
}

/// The outlines a dial has drawn: they are asked for on every frame while
/// it moves.
@MainActor
private final class NumberOutlines {
    private var kept: [Int: NumberOutline] = [:]
    private var locale: Locale?

    func outline(of number: Int, locale: Locale) -> NumberOutline {
        if self.locale != locale {
            kept = [:]
            self.locale = locale
        }
        if let outline = kept[number] { return outline }
        let outline = NumberOutline(number, locale: locale)
        kept[number] = outline
        return outline
    }
}

/// One number, as large as fits.
struct GoalNumber: Shape {
    let goal: Int
    let locale: Locale

    func path(in rect: CGRect) -> Path {
        let outline = NumberOutline(goal, locale: locale)
        guard outline.width > 0 else { return Path() }
        let scale = min(rect.height / outline.height, rect.width / outline.width)
        return outline.path.applying(
            CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: scale))
    }
}

/// The dial's numbers at a position: the goal large in the middle, its
/// neighbours smaller and quieter at the screen's edges. Every size and
/// distance is the prototype's, through `GoalDialMath.lens`.
struct GoalDialNumbers: View, Animatable {
    var position: Double
    /// Points per reference point.
    let scale: CGFloat

    @Environment(\.locale) private var locale
    @State private var outlines = NumberOutlines()

    /// How tall the middle number is, in reference points: one digit, and
    /// two or more, which also have to fit across.
    private static let oneDigit = 226.0
    private static let moreDigits = 182.0
    /// The share of its slot a number may fill.
    private static let fill = 0.9
    static let height: CGFloat = 236

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let numbers = visible
        Canvas { context, size in
            for number in numbers {
                var context = context
                context.translateBy(x: size.width / 2 + number.x, y: size.height / 2)
                context.scaleBy(x: number.scale, y: number.scale)
                context.opacity = number.opacity
                context.fill(number.path, with: .color(.surfaceRaised))
                context.opacity = number.opacity * number.heat
                context.fill(number.path, with: .color(.brandText))
            }
        }
        .frame(height: Self.height * scale)
    }

    private struct Number {
        let path: Path
        let x: CGFloat
        let scale: CGFloat
        let opacity: Double
        /// 1 for the goal, 0 for a neighbour.
        let heat: Double
    }

    private var visible: [Number] {
        let slot = GoalDialMath.lens(0.5) * 2
        let near = Int(position.rounded(.down)) - 1...Int(position.rounded(.up)) + 1
        return near.filter(GoalDialMath.range.contains).compactMap { value in
            let distance = Double(value) - position
            let left = GoalDialMath.lens(distance - 0.5)
            let right = GoalDialMath.lens(distance + 0.5)
            let space = right - left
            let opacity = 1 - GoalDialMath.ease((abs(distance) - 1.17) / 0.68)
            guard opacity > 0 else { return nil }
            let outline = outlines.outline(of: value, locale: locale)
            guard outline.width > 0 else { return nil }
            let height = (value < 10 ? Self.oneDigit : Self.moreDigits) * space / slot
            let fitted = min(height / outline.height, space * Self.fill / outline.width)
            return Number(
                path: outline.path,
                x: (left + right) / 2 * scale,
                scale: fitted * scale,
                opacity: opacity,
                heat: GoalDialMath.ease((0.81 - min(abs(distance), 1)) / 0.47)
            )
        }
    }
}
