// Typography.swift
// The type scale, read from the design reference's boards. Every style is
// SF Pro at a size taken from a board, and scales with Dynamic Type
// relative to the system style named beside it. Huge numerals stop growing
// at `maximumSize`: they are already larger than any accessibility size,
// and the HIG lets large text scale less. The title styles and button
// labels keep their words whole: where a word is wider than the space it
// has, the text shrinks until that word fits, instead of breaking inside
// it. Numbers in the tightly tracked numeral styles are set with
// `Text(trackedNumber:)`, which keeps their last digit whole. In SharedKit,
// so the widgets set their type from the same styles as the app.
import SwiftUI
import UIKit

// Weight and RelativeStyle are our own small enums, not Font.Weight and
// Font.TextStyle, so a style is Hashable and Sendable and maps to UIKit for
// the layout tests.
public struct ShippedTextStyle: Hashable, Sendable {
    public let name: String
    /// Point size at the default text size (Large).
    public let size: CGFloat
    public let weight: Weight
    /// Letter spacing in ems, as the boards write it (-0.07em).
    public let trackingEm: CGFloat
    /// The system style whose scaling it follows.
    public let relativeTo: RelativeStyle
    /// The largest it grows to; nil for no limit.
    public let maximumSize: CGFloat?
    /// Whether the text shrinks to keep a long word whole rather than break
    /// it. On for the title styles, whose words are widest at the largest
    /// sizes, and for button labels, whose line is narrowest; other text
    /// wraps as usual.
    public internal(set) var keepsWordsWhole = false

    public enum Weight: Hashable, Sendable {
        case medium, semibold, bold, heavy

        var font: Font.Weight {
            switch self {
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            }
        }

        var uiKit: UIFont.Weight {
            switch self {
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            }
        }
    }

    public enum RelativeStyle: Hashable, Sendable {
        case largeTitle, title, title2, title3, headline, body, callout, subheadline, footnote, caption

        var font: Font.TextStyle {
            switch self {
            case .largeTitle: return .largeTitle
            case .title: return .title
            case .title2: return .title2
            case .title3: return .title3
            case .headline: return .headline
            case .body: return .body
            case .callout: return .callout
            case .subheadline: return .subheadline
            case .footnote: return .footnote
            case .caption: return .caption
            }
        }

        var uiKit: UIFont.TextStyle {
            switch self {
            case .largeTitle: return .largeTitle
            case .title: return .title1
            case .title2: return .title2
            case .title3: return .title3
            case .headline: return .headline
            case .body: return .body
            case .callout: return .callout
            case .subheadline: return .subheadline
            case .footnote: return .footnote
            case .caption: return .caption1
            }
        }
    }

    /// The point size at a given content size, as `@ScaledMetric` would
    /// give it, capped at `maximumSize`. Tests use it to check layouts.
    public func pointSize(at category: UIContentSizeCategory) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let scaled = UIFontMetrics(forTextStyle: relativeTo.uiKit).scaledValue(for: size, compatibleWith: traits)
        return capped(scaled)
    }

    func capped(_ scaled: CGFloat) -> CGFloat {
        guard let maximumSize else { return scaled }
        return min(scaled, maximumSize)
    }

    /// The letter spacing in points at a point size.
    public func tracking(at pointSize: CGFloat) -> CGFloat {
        pointSize * trackingEm
    }

    /// The matching UIKit font, for measuring.
    public func uiFont(at category: UIContentSizeCategory) -> UIFont {
        UIFont.systemFont(ofSize: pointSize(at: category), weight: weight.uiKit)
    }

    /// The same style drawn at another size at the default text size.
    /// Everything else, its cap included, stays as it is. Where a board
    /// draws a style larger, prefer a named style (`numeralLarge`).
    public func sized(_ size: CGFloat) -> ShippedTextStyle {
        ShippedTextStyle(
            name: name, size: size, weight: weight, trackingEm: trackingEm,
            relativeTo: relativeTo, maximumSize: maximumSize, keepsWordsWhole: keepsWordsWhole
        )
    }
}

extension ShippedTextStyle {
    /// The big count on Today and the share art ("3", "30"). 150 pt heavy.
    /// Set its number with `Text(trackedNumber:)`, as for `numeral` and `stat`.
    public static let display = ShippedTextStyle(
        name: "display", size: 150, weight: .heavy, trackingEm: -0.07,
        relativeTo: .largeTitle, maximumSize: 190
    )
    /// The number in a widget or on the year art ("3", "1,482"). 76 pt.
    public static let numeral = ShippedTextStyle(
        name: "numeral", size: 76, weight: .heavy, trackingEm: -0.06,
        relativeTo: .largeTitle, maximumSize: 110
    )
    /// A stat on You ("13 days in a row"), the count on History. 54 pt.
    public static let stat = ShippedTextStyle(
        name: "stat", size: 54, weight: .heavy, trackingEm: -0.05,
        relativeTo: .largeTitle, maximumSize: 90
    )
    /// A page's headline ("Need a minute?", "Yesterday didn't count."). 44 pt.
    public static let headline = ShippedTextStyle(
        name: "headline", size: 44, weight: .heavy, trackingEm: -0.035,
        relativeTo: .largeTitle, maximumSize: nil, keepsWordsWhole: true
    )
    /// A screen's title ("Settings", "GitHub accounts"). 40 pt.
    public static let screenTitle = ShippedTextStyle(
        name: "screenTitle", size: 40, weight: .heavy, trackingEm: -0.035,
        relativeTo: .largeTitle, maximumSize: nil, keepsWordsWhole: true
    )
    /// Today's line under the count ("Go ship!", "Well done!"). 34 pt.
    public static let title = ShippedTextStyle(
        name: "title", size: 34, weight: .heavy, trackingEm: -0.02,
        relativeTo: .title, maximumSize: nil, keepsWordsWhole: true
    )
    /// The shield's line ("2 more commits"). 30 pt.
    public static let title2 = ShippedTextStyle(
        name: "title2", size: 30, weight: .heavy, trackingEm: -0.02,
        relativeTo: .title2, maximumSize: nil, keepsWordsWhole: true
    )
    /// A large row's title (an account, "Repos"), the share art's line. 26 pt.
    public static let title3 = ShippedTextStyle(
        name: "title3", size: 26, weight: .heavy, trackingEm: -0.02,
        relativeTo: .title3, maximumSize: nil, keepsWordsWhole: true
    )
    /// "of 5 commits" beside the big count. 24 pt.
    public static let countUnit = ShippedTextStyle(
        name: "countUnit", size: 24, weight: .heavy, trackingEm: 0,
        relativeTo: .title3, maximumSize: nil
    )
    /// The streak number beside its flame, a card's title. 20 pt.
    public static let emphasis = ShippedTextStyle(
        name: "emphasis", size: 20, weight: .heavy, trackingEm: 0,
        relativeTo: .headline, maximumSize: nil
    )
    /// Body copy under a headline. 19 pt medium.
    public static let lede = ShippedTextStyle(
        name: "lede", size: 19, weight: .medium, trackingEm: 0,
        relativeTo: .body, maximumSize: nil
    )
    /// A row's label in a list ("Daily goal"). 19 pt bold.
    public static let rowLabel = ShippedTextStyle(
        name: "rowLabel", size: 19, weight: .bold, trackingEm: 0,
        relativeTo: .body, maximumSize: nil
    )
    /// A row's value ("5 commits"). 19 pt semibold.
    public static let rowValue = ShippedTextStyle(
        name: "rowValue", size: 19, weight: .semibold, trackingEm: 0,
        relativeTo: .body, maximumSize: nil
    )
    /// The date or name at the top of a screen ("Thursday"). 17 pt bold.
    public static let eyebrow = ShippedTextStyle(
        name: "eyebrow", size: 17, weight: .bold, trackingEm: 0,
        relativeTo: .headline, maximumSize: nil
    )
    /// Button labels. 17 pt bold. A button's line is short, so at the
    /// largest sizes a long word ("notifications") is wider than it.
    public static let button = ShippedTextStyle(
        name: "button", size: 17, weight: .bold, trackingEm: 0,
        relativeTo: .body, maximumSize: nil, keepsWordsWhole: true
    )
    /// A card's or large row's second line. 16 pt.
    public static let detail = ShippedTextStyle(
        name: "detail", size: 16, weight: .semibold, trackingEm: 0,
        relativeTo: .callout, maximumSize: nil
    )
    /// A card's message. 16 pt medium.
    public static let message = ShippedTextStyle(
        name: "message", size: 16, weight: .medium, trackingEm: 0,
        relativeTo: .callout, maximumSize: nil
    )
    /// Small print, section labels ("Advanced"). 15 pt.
    public static let footnote = ShippedTextStyle(
        name: "footnote", size: 15, weight: .bold, trackingEm: 0,
        relativeTo: .subheadline, maximumSize: nil
    )
    /// Widget and tab labels. 13 pt.
    public static let caption = ShippedTextStyle(
        name: "caption", size: 13, weight: .heavy, trackingEm: 0,
        relativeTo: .footnote, maximumSize: nil
    )

    public static let all: [ShippedTextStyle] = [
        display, numeral, stat, headline, screenTitle, title, title2, title3,
        countUnit, emphasis, lede, rowLabel, rowValue, eyebrow, button, detail,
        message, footnote, caption,
        numeralLarge, widgetLine, numeralUnit, widgetRow, widgetLabel, widgetDetail,
        ringNumber, axisLabel,
    ]
}

// The styles only widgets use, from the Widgets and Lock Screen boards. A
// widget's header is `caption`, as in the app.
extension ShippedTextStyle {
    /// Medium Today's number, larger than `numeral`. 84 pt. Set it with
    /// `Text(trackedNumber:)`.
    public static let numeralLarge = ShippedTextStyle(
        name: "numeralLarge", size: 84, weight: .heavy, trackingEm: -0.06,
        relativeTo: .largeTitle, maximumSize: 110
    )
    /// A widget's main line: the Lock Screen's "3 of 5", and what a widget
    /// says instead of its number ("Finish setting up"). 17 pt heavy.
    public static let widgetLine = ShippedTextStyle(
        name: "widgetLine", size: 17, weight: .heavy, trackingEm: 0,
        relativeTo: .headline, maximumSize: nil
    )
    /// The word under a small widget's number ("of 5", "days"). 15 pt heavy.
    public static let numeralUnit = ShippedTextStyle(
        name: "numeralUnit", size: 15, weight: .heavy, trackingEm: 0,
        relativeTo: .subheadline, maximumSize: nil
    )
    /// A row in a widget's list (a commit's first line). 14 pt bold.
    public static let widgetRow = ShippedTextStyle(
        name: "widgetRow", size: 14, weight: .bold, trackingEm: 0,
        relativeTo: .subheadline, maximumSize: nil
    )
    /// The Lock Screen widget's name ("Shipped"). 13 pt bold.
    public static let widgetLabel = ShippedTextStyle(
        name: "widgetLabel", size: 13, weight: .bold, trackingEm: 0,
        relativeTo: .footnote, maximumSize: nil
    )
    /// The Lock Screen widget's second line ("Two to go"). 13 pt semibold.
    public static let widgetDetail = ShippedTextStyle(
        name: "widgetDetail", size: 13, weight: .semibold, trackingEm: 0,
        relativeTo: .footnote, maximumSize: nil
    )
    /// The count inside the Lock Screen's ring. 18 pt heavy. It stops at
    /// 24, where two digits still fit inside the ring.
    public static let ringNumber = ShippedTextStyle(
        name: "ringNumber", size: 18, weight: .heavy, trackingEm: 0,
        relativeTo: .headline, maximumSize: 24
    )
    /// The letters under a chart's bars (This week's weekdays). 11 pt bold.
    public static let axisLabel = ShippedTextStyle(
        name: "axisLabel", size: 11, weight: .bold, trackingEm: 0,
        relativeTo: .caption, maximumSize: nil
    )
}

/// Applies a text style at its Dynamic Type size, with its tracking.
private struct ShippedFontModifier: ViewModifier {
    let style: ShippedTextStyle
    @ScaledMetric private var size: CGFloat
    @Environment(\.lineLimit) private var lineLimit

    init(style: ShippedTextStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo.font)
    }

    func body(content: Content) -> some View {
        let pointSize = style.capped(size)
        let styled = content
            .font(.system(size: pointSize, weight: style.weight.font))
            .tracking(style.tracking(at: pointSize))
        // Text under a line limit of its own, set on it or on a container
        // around it, keeps that limit and wraps as the screen chose.
        if style.keepsWordsWhole, lineLimit == nil {
            styled
                .lineLimit(Self.wholeWordsLineLimit)
                .minimumScaleFactor(Self.wholeWordsMinimumScale)
        } else {
            styled
        }
    }

    // SwiftUI breaks a word that is wider than its line, and
    // `minimumScaleFactor` alone doesn't stop it. With a line limit as well,
    // it shrinks the whole text instead, only as far as the longest word
    // needs, and still wraps between words.

    /// More lines than any title or button label takes at any size, so it
    /// never truncates.
    private static let wholeWordsLineLimit = 100
    /// The furthest a title shrinks. A word that needs more still breaks: at
    /// the largest size on a 375-point phone, that's a word of more than
    /// about 20 letters in `headline`. Tracking doesn't shrink with the
    /// text, so at this floor `headline`'s -0.035em becomes -0.07em, as
    /// tight as `display`.
    private static let wholeWordsMinimumScale: CGFloat = 0.5
}

extension View {
    /// Sets one of the design system's text styles.
    public func shippedFont(_ style: ShippedTextStyle) -> some View {
        modifier(ShippedFontModifier(style: style))
    }
}

extension Text {
    /// A number for one of the tightly tracked numeral styles (`display`,
    /// `numeral`, `stat`), already formatted ("1,470", "4.2"). It has the
    /// style's tracking between its digits but none after the last. Tracking
    /// also follows the last glyph, so negative tracking makes the text
    /// narrower than its ink, and SwiftUI cuts off the edge of the last digit
    /// (at the largest sizes, up to 13 points of it). Set the style on it as
    /// usual, with `shippedFont`.
    public init(trackedNumber value: String) {
        guard let last = value.last else {
            self = Text(verbatim: value)
            return
        }
        self = Text(verbatim: String(value.dropLast())) + Text(verbatim: String(last)).tracking(0)
    }
}
