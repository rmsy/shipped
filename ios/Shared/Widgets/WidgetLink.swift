import Foundation

/// The links a widget opens Shipped with.
public enum WidgetLink {
    /// Opens Today: every Lock Screen widget, and Home Screen widgets about
    /// today.
    public static let today = URL(string: "shipped://today")
    /// Opens History: the This week widget.
    public static let history = URL(string: "shipped://history")
}
