import SwiftUI
import WidgetKit
import SharedKit

/// How a Home Screen widget is coloured, from the Widgets board: small
/// Today on the brand orange, Streak and This week on black, and medium
/// Today on white. Each keeps its look whatever the phone's appearance, as
/// the board draws them side by side.
///
/// Where iOS takes the background away (StandBy) or draws the widget in one
/// tint (the tinted and clear Home Screen styles), every look turns plain:
/// the system's background, primary and secondary type, and the number in
/// orange, which takes the tint.
enum HomeScreenLook {
    case brand
    case dark
    case light

    /// The appearance the look's colours resolve in; `nil` follows the
    /// phone's.
    var colorScheme: ColorScheme? {
        switch self {
        case .brand: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    var background: Color {
        switch self {
        case .brand: return .brand
        case .dark, .light: return .canvas
        }
    }
}

/// The colours a widget draws with, for its look where it is shown.
struct HomeScreenColors {
    let primary: Color
    let secondary: Color
    /// The big number.
    let number: Color
    /// The commit-grid mark.
    let mark: Color

    init(_ look: HomeScreenLook, isPlain: Bool) {
        switch (look, isPlain) {
        case (.brand, false):
            primary = .onBrand
            secondary = .onBrandSecondary
            number = .onBrand
            mark = .onBrand
        case (.light, false):
            primary = .textPrimary
            secondary = .textSecondary
            number = .textPrimary
            mark = .brandText
        default:
            primary = .textPrimary
            secondary = .textSecondary
            number = .brandText
            mark = .brandText
        }
    }
}

/// Draws `content` in `look`: its background, its appearance, its colours,
/// and the link a tap opens.
struct HomeScreenFrame<Content: View>: View {
    let look: HomeScreenLook
    let link: URL?
    /// What VoiceOver reads: the whole widget is one element.
    let sentence: Text
    @ViewBuilder let content: (HomeScreenColors) -> Content

    /// The largest text size a Home Screen widget lays out at.
    static var largestTypeSize: DynamicTypeSize { .xxxLarge }

    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let isPlain = !showsBackground || renderingMode != .fullColor
        let scheme = isPlain ? nil : look.colorScheme
        content(HomeScreenColors(look, isPlain: isPlain))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sentence)
            .widgetURL(link)
            // A widget's size is fixed: past this, the title, the mark and
            // the caption grow until the number shrinks below them. VoiceOver
            // reads the whole widget as one sentence at any size.
            .dynamicTypeSize(...Self.largestTypeSize)
            .containerBackground(for: .widget) {
                look.background
                    .modifier(Appearance(scheme: scheme))
            }
            .modifier(Appearance(scheme: scheme))
    }
}

/// Fixes the appearance when the look has one.
private struct Appearance: ViewModifier {
    let scheme: ColorScheme?

    func body(content: Content) -> some View {
        if let scheme {
            content.environment(\.colorScheme, scheme)
        } else {
            content
        }
    }
}

/// The big number of a widget: the design system's `numeral` style (76
/// points, heavy, tracked in), which lives in the app, where the widgets
/// can't reach it. It scales with Dynamic Type up to the same cap, takes
/// the height left under what's above it, sits at its foot, and shrinks to
/// fit there.
struct HomeScreenNumeral: View {
    let value: Int
    let color: Color
    @ScaledMetric private var size: CGFloat

    init(_ value: Int, color: Color, size: CGFloat = 76) {
        self.value = value
        self.color = color
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }

    var body: some View {
        let points = min(size, 110)
        Text(value, format: .number)
            .font(.system(size: points, weight: .heavy))
            .tracking(-0.06 * points)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .frame(maxHeight: .infinity, alignment: .bottomLeading)
            .widgetAccentable()
    }
}

/// The widget's name and the commit-grid mark, on the top row: the name
/// first and the mark at the far end, or the mark first, beside the name.
struct HomeScreenHeader: View {
    let title: Text
    let colors: HomeScreenColors
    /// The title in the secondary colour: Streak, This week and medium
    /// Today on the board.
    var isQuiet = false
    var markLeads = false
    @ScaledMetric(relativeTo: .footnote) private var markSide: CGFloat = 15

    var body: some View {
        HStack(spacing: 7) {
            if markLeads { mark }
            title
                .font(.footnote.weight(.heavy))
                .foregroundStyle(isQuiet ? colors.secondary : colors.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            if !markLeads { mark }
        }
    }

    private var mark: some View {
        GridMarkView(colors.mark)
            .frame(width: markSide, height: markSide)
            .widgetAccentable()
    }
}

/// A small widget's body under its header: a number with a word under it,
/// or what the widget says instead of numbers.
struct HomeScreenNumberStack: View {
    let header: HomeScreenHeader
    let message: Text?
    let number: Int
    let caption: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if let message {
                HomeScreenMessage(text: message, colors: header.colors)
            } else {
                HomeScreenNumeral(number, color: header.colors.number)
                caption
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(header.colors.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }
}

/// What a widget says instead of its numbers, at the foot of the widget.
struct HomeScreenMessage: View {
    let text: Text
    let colors: HomeScreenColors

    var body: some View {
        text
            .font(.headline.weight(.heavy))
            .foregroundStyle(colors.primary)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}
