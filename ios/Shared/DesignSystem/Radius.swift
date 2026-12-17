// Radius.swift
// Corner radii, read from the design reference's boards. In SharedKit, so
// the widgets round their corners as the app does.
import CoreGraphics

public enum Radius {
    /// A bar in a chart: This week's bars, in the widget.
    public static let bar: CGFloat = 4
    /// A History cell (42 points square).
    public static let historyCell: CGFloat = 11
    /// The shield's icon tile (76 points square), as the shield draws it.
    public static let iconTile: CGFloat = GridMark.tileCornerRadius
    /// The share art's card.
    public static let artwork: CGFloat = 22
    /// Cards on Today, widgets.
    public static let card: CGFloat = 24
    /// Buttons: half their 56-point height, so a capsule.
    public static let button: CGFloat = 28
}
