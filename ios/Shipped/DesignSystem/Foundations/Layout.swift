// Layout.swift
// Spacing and sizes, read from the design reference's boards. Corner radii
// are in SharedKit (`Radius`), so the widgets share them.
import CoreGraphics

/// The gaps the boards use, smallest first.
enum Spacing {
    /// Between a label and its second line.
    static let xxs: CGFloat = 4
    /// Between History cells.
    static let xs: CGFloat = 6
    /// Between stacked buttons ("Share" over "Done").
    static let s: CGFloat = 10
    /// A row's vertical padding; the big count's gap to its fill.
    static let m: CGFloat = 14
    /// A large row's vertical padding.
    static let l: CGFloat = 18
    /// Inside a card.
    static let card: CGFloat = 20
    /// The screen's side margin.
    static let screen: CGFloat = 24
    /// Between groups on a page.
    static let xl: CGFloat = 34
    /// Above a page's buttons.
    static let xxl: CGFloat = 44
}

enum Size {
    /// The HIG's minimum hit target.
    static let minimumHitTarget: CGFloat = 44
    /// A button's height at the default text size; it grows with the text.
    static let buttonHeight: CGFloat = 56
    /// A History cell.
    static let historyCell: CGFloat = 42
    /// The selected History cell's ring.
    static let selectionRing: CGFloat = 2
    /// The flame beside the streak, at the default text size.
    static let flameHeight: CGFloat = 24
}
