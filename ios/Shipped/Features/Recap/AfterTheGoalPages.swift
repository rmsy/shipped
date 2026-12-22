// AfterTheGoalPages.swift
// The four pages of the After the goal board. Each takes its colours from
// the sequence (`.foregroundStyle`), so it reads on orange, black or white.
// Nothing here uses red, a down arrow or a later-than-usual finish: a day
// slower than usual has no page.
import SwiftUI
import SharedKit

/// A page's frame: the content centred in the space above the buttons,
/// scrolling when the text is too large to fit.
struct RecapPageFrame<Content: View>: View {
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: alignment, spacing: 0) {
                    content
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height,
                       alignment: Alignment(horizontal: alignment, vertical: .center))
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The page's small title ("Goal met", "Next stop").
private struct Eyebrow: View {
    let text: Text

    var body: some View {
        text
            .shippedFont(.emphasis)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Text under the big line: the page's secondary colour.
private struct Secondary: ViewModifier {
    @Environment(\.recapPageLook) private var look

    func body(content: Content) -> some View {
        content.foregroundStyle(look.secondary)
    }
}

/// A bar that grows to `share` of the width when it appears, over a faint
/// track if asked.
private struct GrowingBar: View {
    let share: Double
    var track = false

    @State private var grown = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                if track { Capsule().opacity(0.25) }
                Capsule()
                    .frame(width: proxy.size.width * (grown ? share : 0))
                    .shippedAnimation(Motion.grow, value: grown)
            }
        }
        .frame(height: Spacing.m)
        .accessibilityHidden(true)
        .onAppear { grown = true }
    }
}

/// "commit" or "commits" after a big number shown on its own. Two strings,
/// since a plural variation must contain its number (Xcode's String
/// Catalog rule) and the number is drawn separately.
struct CommitsUnit: View {
    let count: Int

    var body: some View {
        if count == 1 {
            Text("commit", tableName: "Recap", comment: "After a big count of 1, without the number.")
        } else {
            Text("commits", tableName: "Recap", comment: "After a big count, without the number: 'commits' after '37'.")
        }
    }
}

/// The weekday's one-letter name, as under a week's days.
private func weekdayInitial(_ date: Date) -> Text {
    Text(date, format: .dateTime.weekday(.narrow))
}

// MARK: - The streak

/// "Goal met", the streak rolling up from yesterday's number, and the
/// week's days.
struct StreakPageView: View {
    let page: StreakPage

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var shown: Int

    init(page: StreakPage) {
        self.page = page
        _shown = State(initialValue: max(page.length - 1, 0))
    }

    var body: some View {
        RecapPageFrame {
            Eyebrow(text: Text("Goal met", tableName: "Recap", comment: "Title of the streak page after the recap."))
            Self.number(shown, locale: locale)
                .padding(.top, Spacing.xs)
            Group {
                // Without the number, so two strings: a plural variation must
                // contain its number (Xcode's String Catalog rule).
                if page.length == 1 {
                    Text("day in a row", tableName: "Recap",
                         comment: "Under the streak's big number when it is 1, without the number.")
                } else {
                    Text("days in a row", tableName: "Recap",
                         comment: "Under the streak's big number, without the number: 'days in a row' after '13'.")
                }
            }
            .shippedFont(.title)
            weekRow
                .padding(.top, Spacing.xl)
        }
        .accessibilityElement(children: .contain)
        .task {
            guard shown != page.length else { return }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 700))
            withShippedAnimation(Motion.pop, reduceMotion: reduceMotion) { shown = page.length }
        }
    }

    /// The streak at display size, its last digit whole, rolling from one
    /// number to the next.
    static func number(_ value: Int, locale: Locale) -> some View {
        Text(trackedNumber: value.formatted(.number.locale(locale)))
            .shippedFont(.display)
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .contentTransition(.numericText(value: Double(value)))
    }

    private var weekRow: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Array(page.week.enumerated()), id: \.offset) { _, day in
                VStack(spacing: Spacing.s) {
                    DayDot(state: day.state)
                    weekdayInitial(day.date)
                        .shippedFont(.caption)
                        .modifier(Secondary())
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label(for: day))
            }
        }
    }

    private func label(for day: StreakPage.Day) -> Text {
        let name = Text(day.date, format: .dateTime.weekday(.wide))
        switch day.state {
        case .met:
            return Text("\(name): goal met", tableName: "Recap", comment: "VoiceOver: a day on the streak page.")
        case .missed:
            return Text("\(name): goal not met", tableName: "Recap", comment: "VoiceOver: a day on the streak page.")
        case .dayOff:
            return Text("\(name): day off", tableName: "Recap", comment: "VoiceOver: a day on the streak page.")
        case .beforeFirst:
            return name
        case .upcoming:
            return Text("\(name): still to come", tableName: "Recap", comment: "VoiceOver: a day later this week.")
        }
    }
}

/// One day of the streak's week: filled when met, a ring when not, a
/// dashed ring on a day off, faint for days to come and days before the
/// first one the app shows. Shape, not colour, tells them apart.
private struct DayDot: View {
    let state: StreakPage.DayState

    @ScaledMetric(relativeTo: .caption) private var diameter = Size.historyCell * 0.8

    var body: some View {
        ZStack {
            switch state {
            case .met:
                Circle()
            case .missed:
                Circle().strokeBorder(lineWidth: Size.selectionRing)
            case .dayOff:
                Circle().strokeBorder(style: StrokeStyle(lineWidth: Size.selectionRing, dash: [3, 3]))
            case .beforeFirst, .upcoming:
                Circle().strokeBorder(lineWidth: Size.selectionRing).opacity(0.3)
            }
        }
        .frame(width: min(diameter, Size.historyCell), height: min(diameter, Size.historyCell))
    }
}

// MARK: - Faster than usual

/// "Faster than usual": how much earlier, today's time and the usual time
/// for this weekday, as two bars.
struct FinishPageView: View {
    let page: FinishPage

    var body: some View {
        let early = page.earlierBy.formatted(.units(allowed: [.hours, .minutes], width: .wide))
        let weekday = page.weekday.formatted(.dateTime.weekday(.wide))
        let time = Date.FormatStyle.dateTime.hour().minute()
        RecapPageFrame {
            Eyebrow(text: Text("Faster than usual", tableName: "Recap",
                               comment: "Title of the page when today's goal was met earlier than usual."))
            Text("\(early) early", tableName: "Recap",
                 comment: "How much earlier than usual today's goal was met, as '3 hours early'.")
                .shippedFont(.headline)
                .padding(.top, Spacing.s)
            Text("You usually finish a \(weekday) around \(page.usual, format: time). Today you were done at \(page.today, format: time).",
                 tableName: "Recap",
                 comment: "Under '3 hours early': the usual time for this weekday, then today's.")
                .shippedFont(.lede)
                .modifier(Secondary())
                .padding(.top, Spacing.s)
            VStack(alignment: .leading, spacing: Spacing.l) {
                bar(label: Text("Today", tableName: "Recap", comment: "Label of today's bar on the faster page."),
                    time: page.today, share: page.todayShare)
                bar(label: Text("A usual \(weekday)", tableName: "Recap",
                                comment: "Label of the usual time's bar, as 'A usual Thursday'."),
                    time: page.usual, share: page.usualShare)
                    .modifier(Secondary())
            }
            .padding(.top, Spacing.xl)
        }
    }

    private func bar(label: Text, time: Date, share: Double) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    label
                    Spacer(minLength: Spacing.s)
                    Text(time, format: .dateTime.hour().minute())
                }
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    label
                    Text(time, format: .dateTime.hour().minute())
                }
            }
            .shippedFont(.detail)
            GrowingBar(share: share)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - This week so far

/// "This week so far": the week's total and a bar for each day, today's
/// the strongest.
struct WeekPageView: View {
    let page: WeekPage

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.locale) private var locale
    @State private var grown = false

    var body: some View {
        RecapPageFrame {
            Eyebrow(text: Text("This week so far", tableName: "Recap", comment: "Title of the week page after the recap."))
            Self.total(page.total, locale: locale)
                .padding(.top, Spacing.xs)
            CommitsUnit(count: page.total)
                .shippedFont(.title)
            bars
                .padding(.top, Spacing.xl)
            if let best = bestLine {
                best
                    .shippedFont(.lede)
                    .modifier(Secondary())
                    .padding(.top, Spacing.l)
            }
        }
        .onAppear { grown = true }
    }

    /// The week's total, its last digit whole.
    static func total(_ value: Int, locale: Locale) -> some View {
        Text(trackedNumber: value.formatted(.number.locale(locale)))
            .shippedFont(.numeral)
            .lineLimit(1)
            .minimumScaleFactor(0.3)
    }

    private var bars: some View {
        let most = max(page.days.compactMap(\.commits).max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: Spacing.s) {
            ForEach(Array(page.days.enumerated()), id: \.offset) { _, day in
                VStack(spacing: Spacing.s) {
                    GeometryReader { proxy in
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: Spacing.xs, style: .continuous)
                                .frame(height: barHeight(day, most: most, full: proxy.size.height))
                                .opacity(day.isToday ? 1 : (contrast == .increased ? 0.6 : 0.4))
                        }
                    }
                    .shippedAnimation(Motion.grow, value: grown)
                    weekdayInitial(day.date)
                        .shippedFont(.caption)
                        .modifier(Secondary())
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label(for: day))
            }
        }
        .frame(height: Spacing.xxl * 3)
    }

    private func barHeight(_ day: WeekPage.Day, most: Int, full: CGFloat) -> CGFloat {
        guard grown, let commits = day.commits else { return 0 }
        return max(Spacing.xs, full * CGFloat(commits) / CGFloat(most))
    }

    private func label(for day: WeekPage.Day) -> Text {
        let name = Text(day.date, format: .dateTime.weekday(.wide))
        guard let commits = day.commits else {
            return Text("\(name): still to come", tableName: "Recap", comment: "VoiceOver: a day later this week.")
        }
        return Text("\(name): \(commits) commits", tableName: "Recap",
                    comment: "VoiceOver: a day's bar on the week page, as 'Monday: 6 commits'.")
    }

    private var bestLine: Text? {
        switch page.best {
        case .since(let weekStart):
            let sameYear = Calendar.current.isDate(weekStart, equalTo: .now, toGranularity: .year)
            let month = sameYear
                ? weekStart.formatted(.dateTime.month(.wide))
                : weekStart.formatted(.dateTime.month(.wide).year())
            return Text("Your best week since \(month).", tableName: "Recap",
                        comment: "Under the week's bars, as 'Your best week since October.'.")
        case .onRecord:
            return Text("Your best week yet.", tableName: "Recap",
                        comment: "Under the week's bars, when no earlier week was bigger.")
        case .none:
            return nil
        }
    }
}

// MARK: - Next stop

/// "Next stop": the days to the next streak milestone. No reward is
/// promised: app icons as rewards and the year card are not in v1.
struct MilestonePageView: View {
    let page: MilestonePage

    var body: some View {
        RecapPageFrame {
            Eyebrow(text: Text("Next stop", tableName: "Recap", comment: "Title of the page about the next streak milestone."))
            Text("\(page.daysToGo) days", tableName: "Recap",
                 comment: "How many days are left to the next streak milestone, as '17 days'.")
                .shippedFont(.headline)
                .padding(.top, Spacing.s)
            Text("to \(page.milestone) in a row.", tableName: "Recap",
                 comment: "Under '17 days': the milestone, as 'to 30 in a row.'.")
                .shippedFont(.lede)
                .modifier(Secondary())
                .padding(.top, Spacing.s)
            VStack(alignment: .leading, spacing: Spacing.s) {
                GrowingBar(share: Double(page.current) / Double(max(page.milestone, 1)), track: true)
                Text("Day \(page.current) of \(page.milestone)", tableName: "Recap",
                     comment: "Under the bar to the next milestone, as 'Day 13 of 30'.")
                    .shippedFont(.detail)
            }
            .padding(.top, Spacing.xl)
        }
    }
}
