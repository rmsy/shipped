import SwiftUI
import WidgetKit
import SharedKit

/// Each day's commits this week as bars, medium, on black (#127). Tapping it
/// opens History.
struct WeekWidget: Widget {
    static let kind = "HomeScreenWeek"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: HomeScreenProvider()) { entry in
            WeekView(entry: entry)
        }
        .configurationDisplayName(HomeScreenCopy.thisWeek)
        .description(HomeScreenCopy.thisWeekDescription)
        .supportedFamilies([.systemMedium])
    }
}

/// The board's This week: "This week" and the mark, then a bar a day with
/// its weekday's letter. Today's bar is orange and the others grey, as on
/// the board; a day still to come, or with no record, is a stub.
struct WeekView: View {
    let entry: HomeScreenEntry

    var body: some View {
        HomeScreenFrame(look: .dark, link: WidgetLink.history,
                        sentence: HomeScreenCopy.weekSentence(entry.model, week: entry.week)) { colors in
            VStack(alignment: .leading, spacing: 4) {
                HomeScreenHeader(title: HomeScreenCopy.thisWeek, colors: colors, isQuiet: true)
                if let message = HomeScreenCopy.message(entry.model) {
                    HomeScreenMessage(text: message.label, colors: colors)
                } else if let week = entry.week {
                    WeekBars(week: week, colors: colors)
                        .padding(.top, 8)
                }
            }
        }
    }
}

/// The seven bars, tallest at the full height left under the header.
struct WeekBars: View {
    let week: WidgetWeek
    let colors: HomeScreenColors
    /// The board's stub, for a day with nothing to show.
    private static let stub: CGFloat = 4
    private static let corner: CGFloat = 4

    var body: some View {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(week.days) { day in
                VStack(spacing: 5) {
                    GeometryReader { space in
                        let height = max(space.size.height * week.barFraction(day), Self.stub)
                        bar(day)
                            .frame(height: height)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Text(verbatim: Self.letter(day.day.weekday, symbols: symbols))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(colors.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private func bar(_ day: WidgetWeek.Day) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        if day.isToday {
            shape.fill(.brand).widgetAccentable()
        } else {
            shape.fill(.surfaceRaised)
        }
    }

    /// The weekday's shortest name in the user's language: "M", "T".
    private static func letter(_ weekday: Weekday, symbols: [String]) -> String {
        // Calendar's symbols start on Sunday.
        let index = weekday.days(after: .sunday)
        return symbols.indices.contains(index) ? symbols[index] : ""
    }
}
