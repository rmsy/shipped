// TodayParts.swift
import SwiftUI
import SharedKit

/// The top of Today: the day on the left, the streak on the right, and the
/// card slot under them.
struct TodayHeader: View {
    let date: Text
    let streak: Int
    /// Whether it sits on the fill (goal met).
    var onFill: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.s))
            layout {
                date
                    .shippedFont(.eyebrow)
                    .foregroundStyle(onFill ? Color.onBrandSecondary : Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                // A first day has no streak yet: nothing to show.
                if streak > 0 {
                    StreakCount(days: streak, onFill: onFill)
                }
            }
            TodayCardSlot()
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How Today names a day at its top.
enum TodayDate {
    /// "Thursday", as on the Today board.
    static func weekday(_ day: DayKey?, now: Date, timeZone: TimeZone) -> Text {
        Text(date(day, now: now, timeZone: timeZone), format: style(.dateTime.weekday(.wide), timeZone))
    }

    /// "Saturday, December 12", as on the Day off and Streak ended boards.
    static func full(_ day: DayKey?, now: Date, timeZone: TimeZone) -> Text {
        Text(date(day, now: now, timeZone: timeZone),
             format: style(.dateTime.weekday(.wide).month(.wide).day(), timeZone))
    }

    private static func style(_ style: Date.FormatStyle, _ timeZone: TimeZone) -> Date.FormatStyle {
        var style = style
        style.timeZone = timeZone
        return style
    }

    /// Noon on Shipped's day, so a day that runs past midnight is still
    /// named by the date it started on; now when the day isn't known.
    private static func date(_ day: DayKey?, now: Date, timeZone: TimeZone) -> Date {
        guard let day else { return now }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? now
    }
}

/// A full-height page on the screen's background that scrolls only when its
/// content is taller than the screen, as at the largest text sizes.
/// `content` gets the visible height, to fill at least that.
struct TodayPage<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content(proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
