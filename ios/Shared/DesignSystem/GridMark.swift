// GridMark.swift
// The commit-grid mark: the small 3 by 3 glyph that stands for Shipped on
// the shield, the widgets, the pass and the share art. Drawn from the
// boards' SVG: a 15-unit square, cells 4 units wide with 1.5 between them
// and corners of 1.
import SwiftUI
import UIKit

public struct GridMark: Shape {
    /// The boards' geometry, in units of a 15 by 15 square.
    static let side: CGFloat = 15
    static let cell: CGFloat = 4
    static let pitch: CGFloat = 5.5
    static let cornerRadius: CGFloat = 1

    public init() {}

    /// The nine cells, laid out in a square of `side` points at `origin`,
    /// row by row from the top left.
    public static func cellRects(side: CGFloat, origin: CGPoint = .zero) -> [CGRect] {
        let scale = side / Self.side
        return (0..<3).flatMap { row in
            (0..<3).map { column in
                CGRect(
                    x: origin.x + CGFloat(column) * pitch * scale,
                    y: origin.y + CGFloat(row) * pitch * scale,
                    width: cell * scale,
                    height: cell * scale
                )
            }
        }
    }

    public func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        let radius = Self.cornerRadius * side / Self.side
        var path = Path()
        for cell in Self.cellRects(side: side, origin: origin) {
            path.addRoundedRect(in: cell, cornerSize: CGSize(width: radius, height: radius))
        }
        return path
    }

    /// The shield's tile, from the Shield board: 76 points square with
    /// corners of 17, the mark 40 points wide in its middle.
    public static let tileSide: CGFloat = 76
    public static let tileCornerRadius: CGFloat = 17
    public static let tileMarkSide: CGFloat = 40

    /// The mark as an image, for UIKit surfaces. `color` is resolved
    /// against `traits`.
    public static func image(
        side: CGFloat,
        color: UIColor,
        traits: UITraitCollection = .current
    ) -> UIImage {
        render(side: side, traits: traits) { _ in
            paint(GridMark().path(in: CGRect(x: 0, y: 0, width: side, height: side)), color, traits)
        }
    }

    /// The shield's icon: the mark in `onBrand` on a brand-orange tile.
    public static func shieldIcon(traits: UITraitCollection = .current) -> UIImage {
        render(side: tileSide, traits: traits) { bounds in
            let tile = Path(roundedRect: bounds, cornerRadius: tileCornerRadius, style: .continuous)
            paint(tile, ShippedColor.brand.uiColor, traits)
            let inset = (tileSide - tileMarkSide) / 2
            paint(GridMark().path(in: bounds.insetBy(dx: inset, dy: inset)), ShippedColor.onBrand.uiColor, traits)
        }
    }

    private static func render(
        side: CGFloat,
        traits: UITraitCollection,
        draw: (CGRect) -> Void
    ) -> UIImage {
        let size = CGSize(width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: traits))
        return renderer.image { _ in draw(CGRect(origin: .zero, size: size)) }
    }

    private static func paint(_ path: Path, _ color: UIColor, _ traits: UITraitCollection) {
        color.resolvedColor(with: traits).setFill()
        UIBezierPath(cgPath: path.cgPath).fill()
    }
}

/// The flame beside the streak count, from the Today board's SVG. Its inner
/// tongue is a hole, so whatever is behind it (the screen or the fill)
/// shows through, as on the board. Fill it with `FillStyle(eoFill: true)`;
/// `FlameMark` does.
public struct Flame: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        // The SVG's viewBox is -4 -4 108 128.
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.minX + (x + 4) / 108 * rect.width,
                y: rect.minY + (y + 4) / 128 * rect.height
            )
        }
        var path = Path()
        path.move(to: point(50, 4))
        path.addCurve(to: point(84, 76), control1: point(56, 26), control2: point(84, 40))
        path.addCurve(to: point(50, 116), control1: point(84, 98), control2: point(69, 116))
        path.addCurve(to: point(16, 76), control1: point(31, 116), control2: point(16, 98))
        path.addCurve(to: point(32, 40), control1: point(16, 60), control2: point(24, 50))
        path.addCurve(to: point(46, 58), control1: point(34, 52), control2: point(40, 58))
        path.addCurve(to: point(50, 4), control1: point(42, 40), control2: point(44, 20))
        path.closeSubpath()

        path.move(to: point(50, 62))
        path.addCurve(to: point(66, 94), control1: point(56, 74), control2: point(66, 80))
        path.addCurve(to: point(50, 112), control1: point(66, 106), control2: point(59, 112))
        path.addCurve(to: point(34, 94), control1: point(41, 112), control2: point(34, 106))
        path.addCurve(to: point(50, 62), control1: point(34, 84), control2: point(44, 76))
        path.closeSubpath()
        return path
    }

    /// Width over height, from the viewBox.
    public static let aspectRatio: CGFloat = 108.0 / 128.0
}

/// The grid mark as a view, sized by its frame. Decorative: VoiceOver
/// skips it.
public struct GridMarkView: View {
    private let style: Color

    public init(_ style: Color = .brand) {
        self.style = style
    }

    public var body: some View {
        GridMark()
            .fill(style)
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

/// The flame as a view, sized by its frame. Decorative: VoiceOver skips it.
public struct FlameMark: View {
    private let style: Color

    public init(_ style: Color = .brand) {
        self.style = style
    }

    public var body: some View {
        Flame()
            .fill(style, style: FillStyle(eoFill: true))
            .aspectRatio(Flame.aspectRatio, contentMode: .fit)
            .accessibilityHidden(true)
    }
}
